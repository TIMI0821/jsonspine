# jsonspine

**一个零拷贝、非递归、支持原位编辑的 JSON 内核。**

它不只是"把 JSON 读成树"。它把文档读成一张**跨度索引**（span index），因此能同时回答四个问题：
这份文档里有什么、某个值的原始字节长什么样、整棵树有多深，以及——**改一个值而不重排整个文件**。

已发布：`moon add TIMI0821/jsonspine` ｜ [包页面](https://mooncakes.io/docs/TIMI0821/jsonspine) ｜ [仓库](https://github.com/TIMI0821/jsonspine) ｜ Apache-2.0

```moonbit
// 依赖：moonbitlang/core/encoding/utf8（仅用于把输出字节转成可打印的 String）
let doc = @core.Doc::parse_string("{\"a\":  1,   \"b\": {\"x\":[true]}}")
println(doc.get_pointer("/b/x/0").unwrap().as_bool().unwrap())   // true
println(@utf8.decode_lossy(doc.set_pointer_string("/b", "{\"x\":[false]}")))
// {"a":  1,   "b": {"x":[false]}}   ← 注意 "a":  1,   中间的空格还在
```

`as_bool()` 返回 `Bool?`，`.unwrap()` 之后才是 `Bool`——本项目所有"可能不是这个类型"的取值都返回 `Option`，不抛异常、也不返回假默认值。

最后一行是本项目的全部意义：`"a":  1,   ` 这三个空格能被保留，是因为它们**从来没有被解析进任何数据结构，也从来没有被重新生成**。

---

## 1. 为什么需要另一个 JSON 库

mooncakes.io 上已经有十来个 JSON 包，`moonbitlang/core/json` 也在标准库里。它们都是**物化型**（materializing）读者：解析时把文档复制进 `Json` 枚举，写回时再遍历枚举重新生成文本。这条路简单、正确，但付三笔代价：

| 代价 | 后果 |
| --- | --- |
| **复制** | `String`/数字全部重新分配。1.6 MiB 的文档读完，堆上多出接近 1.6 MiB，中途还有大量小对象。 |
| **重排** | 输出是"重新生成"的，不是"原来那份"。缩进被统一、`1.0` 打印成 `1`、`\/` 被规范成 `/`、空行消失（`core/json` 实测如此，见 §4 场景二）。所以任何"读进来改一个字段再存回去"的流程，都会让整个文件的 diff 变脏。 |
| **递归** | `parse_value` 调用 `parse_array` 调用 `parse_value`，深度 = 栈深度。所以读者**必须**在某个深度上设一道闸，并在闸门之外另备一条路。`core/json` 的做法是混合的：前 128 层递归（快），超出后把剩余文档交给 `stack_safe_parse` 的显式栈（稳）。这是对的设计，代价是两套代码路径，且深文档只能走慢的那条——见 §4 场景一的实测。 |

`jsonspine` 把这三笔都去掉，代价是**放弃物化**：你拿到的是指向原始字节的 `Value`，不是 `Json` 值。这个取舍决定了它的适用场景——见 §7。

---

## 2. 三个设计决定

### 2.1 跨度索引：不复制，只记位置

解析产出的是**节点竞技场**（node arena），一条扁平的 `Array[Int32]`，每 8 个槽位一个节点：

```
lane 0  kind          lane 4  key_end
lane 1  start         lane 5  first_child
lane 2  end           lane 6  next_sibling
lane 3  key_start     lane 7  child_count
```

叶子节点在 lane 1/2 里存的是一对字节偏移，指向 `src` 里那段原文。`Value::raw()` 返回的 `BytesView` 是那段字节的**视图**，零拷贝。`Value::string_bytes()` 同理——只有真的需要反转义时才分配（`as_string()`）。

容器节点不存子节点数组，只存 `first_child` 和 `next_sibling`，兄弟关系是链表。于是**节点数 = 1 + 成员数**，没有额外的数组头，索引大小是 `32 × 节点数`（8 个 `Int32`）。

这个代价要说清楚：对基准语料（12000 条记录、1.62 MiB、**156001** 个节点）索引占 **4.76 MiB**，比源文本还大。**它不省内存**——它省的是**复制**和**保真**：

- **载荷零拷贝**：所有字符串和数字仍然躺在 `src` 里，`raw()` 只返回视图。物化读者要为每个字符串、每个数字、每个容器各分配一个对象，那是 15 万次分配换来的"方便"。
- **span 是 O(1) 的**：拿到任何值，立刻知道它在原文的哪几个字节。这是原位编辑的前提，也是物化读者结构上给不出的东西——它的值是"一个新造的对象"，不是"原文的一处"。
- **索引是可压的**：`kind` 只需要 4 位，`count` 在多数容器里能塞进 `first` 的高位。当前留 8 个完整 lane 是拿空间换无分支访问，这是一条明确可走的优化路径，不是未知。

一个诚实的提醒：如果你的文档是"一遍读完就扔"，索引的 32 字节/节点就是纯开销，`core/json` 更合适。这个库的索引成本要由"多处访问同一份文档"或"改一处保留其余"来摊平。

### 2.2 非递归：显式栈，深度只受内存限制

`Doc::parse` 是一个三态状态机（`mode` 0 = 期待值，1 = 值之后，2 = 期待键）加一个**显式容器栈**。没有一个函数调用自己。深度上限是 `Options.max_depth`（默认 512），这是个**策略**而不是**物理限制**——把它调到 `1 << 20`，10 万层嵌套也能解析。

`Doc::to_string` 同理：迭代式遍历，用一个 `descend` 标志区分"刚进入一个容器"和"从子节点回来"，靠它决定该写 `,` 还是该写 `]`。

### 2.3 原位编辑：替换字节，不重排文档

`set_pointer` / `remove_pointer` 的语义是"在源字节上剪一刀"：

1. 用指针找到目标 `Value`，取其 `span()`；
2. 校验替换值是合法 JSON（拒绝造出一份读不回来的文档）；
3. 输出 `src[0..span.start] + 新值 + src[span.end..]`。

`remove_pointer` 更细，要连带处理分隔逗号，分三种情况：删首元素（吃掉后面的逗号）、删末元素（吃掉前面的逗号）、删唯一元素（容器变空）。删完再 `Doc::parse` 一次，结果依然合法——这条有测试守着。

---

## 3. 安装与工具链

```bash
moon add TIMI0821/jsonspine
```

`moon.mod` 声明：

```toml
name = "TIMI0821/jsonspine"
version = "0.1.0"
preferred_target = "wasm-gc"
license = "Apache-2.0"
```

本仓库开发与验证使用的工具链版本（**可复现的基准**）：

| 组件 | 版本 |
| --- | --- |
| `moon` | `0.1.20261126 (ccd306a 2026-11-26)` |
| `moonc` | `v1.0.0-rc1+3c0520448` |
| 验证目标 | `wasm-gc`、`js`（本地与 CI）、`native`（CI：Linux + gcc 15.2、Windows + MSVC 14.52） |

```bash
moon version --all     # 确认你的版本
```

> `native` 目标需要本机 C 编译器（GCC/Clang 或 MSVC）。CI 里两条链路都跑了：`verify (native)` 用 `ubuntu-latest` 的 gcc 15.2，`native on MSVC (windows)` 用 Windows 上的 Visual C++ 14.52，各自编译并跑通全部 70 个测试。开发机（Windows）没有 C 工具链，所以 `native` 在本地不是可复现项。

---

## 4. 四个使用场景

### 场景一：深嵌套文档的安全读取

日志管道、图数据、递归配置里会出现构造出来的深文档。任何递归读者都必须在这里做一道选择：设一个深度闸并拒绝，或者另备一条非递归的路。`jsonspine` 从第一行起就只有非递归那一条，所以"深"不是特例，是常态。

```moonbit
// 10 万层嵌套数组
let depth = 100_000
let text = "[".repeat(depth) + "]".repeat(depth)
let doc = @core.Doc::parse_with(
  @utf8.encode(text),
  @core.Options::new(max_depth=depth + 1),
)
println(doc.max_depth())         // 100000
println(doc.to_bytes().length()) // 200000，逐字节原样回写
```

### 但要说清楚：`core/json` 也能读

写这个项目时我以为是"我们能读、它崩"。**实测之后发现不是**（`bench/deep` 就是为此重写的）。

`moonbitlang/core/json` 是**混合**读者：`parse_array` / `parse_object` 带着一个 `remaining_available_depth` 预算，预算用完就把剩余文档交给 `stack_safe_parse`，那里的容器放在显式栈上。默认预算 128，所以 10 万层它照样读得下来。早先我测出"core 爆栈"，是因为我把 `max_nesting_depth` 调到 10 万，等于**关掉了它的兜底路径**，逼它递归到底——那是我用错 API 造出来的假象，不是它的问题。

真实的差异是**代价**，同一台机器（wasm-gc）、同一个输入，每字节耗时：

| 嵌套深度 | jsonspine | core json | 说明 |
| --- | --- | --- | --- |
| 1 000 | 18 ns/B | 31 ns/B | 本项目每层少分配一个 `Map`/`Vec` |
| 5 000 | 37 ns/B | 38 ns/B | **基本持平** |
| 10 000 | 37 ns/B | 44 ns/B | |
| 100 000 | 35 ns/B | 103 ns/B | core 每层留一个堆帧且全程持有 |

结论比"崩 vs 不崩"弱，但它是真的：**jsonspine 的每字节成本在三个数量级上保持平坦（35–37 ns/B），混合读者随深度上升。** 1 万层以内差距不大，到了 10 万层是 3 倍。这个差距来自"只有一条路径"——没有预算、没有阈值、没有两套策略之间的切换。

```bash
moon run bench/deep --target wasm-gc -- 1000 core
moon run bench/deep --target wasm-gc -- 1000 spine
moon run bench/deep --target wasm-gc -- 100000 core
moon run bench/deep --target wasm-gc -- 100000 spine
```

### 场景二：精确的整数与逐字节往返

JSON 的数字是十进制字面量。物化读者必须把它变成一个**数值**，而 `Json` 里最自然的数值类型是 `Double`——`core/json` 就是这样：`Number(Double, repr~ : String?)`。`repr` 很聪明，它保住了"打印回去还是原文"；但**值仍然是 Double**。`12345678901234567890` 装进 Double 就不再是它自己（打印出来是 `12345678901234567000`），`repr` 只是一件让它重新打印时看起来对的外套。

`jsonspine` 不装这个数值：数字就是它的文本。

```moonbit
let doc = @core.Doc::parse_string("12345678901234567890")
let n = doc.root()
println(n.as_int64())            // None：超出 Int64，明确拒绝而不是截断
println(n.as_double())           // Some(12345678901234567000)：要近似就给近似，它明显不再等于原文
println(n.number_text().unwrap())// 12345678901234567890：原文一字不差
```

三件事分开：**原文**永远在，**近似值**按需索取，**精确整数**只在真的精确时才给。
（示例中的 `None` / `Some(…)` 是 `Option` 的显示形式；要取用值再 `.unwrap()`。）

### 两个可观测的差异（实测，不是推测）

`Double` 优先的模型有几个能直接看到的后遗症。用 `core/json` 解析再 `stringify`：

| 输入 | `core/json` 输出 | `jsonspine` 输出 |
| --- | --- | --- |
| `1.0` | `1` | `1.0` |
| `"a\/b"` | `"a/b"` | `"a\/b"` |
| `12345678901234567890` | `12345678901234567890` | `12345678901234567890` |
| 带缩进/空行的源文本 | 压缩、重排 | `to_string()` 同样压掉空白；`to_bytes()` 与 `set_pointer()` 保留 |

前两行是**拼写丢失**：`1.0` 的尾零没了，因为 Double 往返"干净"时 `repr` 不会被保留；`\/` 被规范化成 `/`，因为转义在解析时就被消费掉了。

第三行值得单独说：大整数**打印**是正确的，因为 `repr` 兜住了。但你不能拿它做精确运算——里面的值是 Double。这是"看起来对"和"就是对的"之间的区别。

第四行要说准确：**空白不属于任何节点**，所以 `to_string()` 会把空白压掉——它重建的是"值"，不是"文件"。要拿到绝对原文用 `to_bytes()`；要"改一处、其余字节不动"用 `set_pointer()`（它直接拼源字节，连空白都算在内）。`is_verbatim()` 精确回答"这一次 `to_string()` 是否恰好等于原文"：

```bash
moon run cmd/main -- check '{"a":1,"b":2}'    # verbatim=true
moon run cmd/main -- check '{"a": 1, "b": 2}' # verbatim=false（空白不属于节点）
moon run cmd/main -- check '1.0'              # verbatim=true（数字拼写保留）
moon run cmd/main -- check '"a\/b"'           # verbatim=true（转义选择保留）
```

**键顺序它没输。** `Json::Object` 是 `Map[String, Json]`，实测保留插入顺序，`{"b":1,"a":2}` 原样输出。这条我原本以为会丢，测完发现不会，就不写进卖点。

所以"逐字节往返"的准确范围是：**在紧凑文档上，`to_string()` 与原文逐字节相同**；`conformance_test.mbt` 里 42 份接受文档全部验证了"读-写-读三轮收敛到同一份字节"。

### 场景三：改一个字段，diff 里只有那一个字段

配置管理、代码生成、结构化数据的批处理——这些场景里"保存"不等于"重写"。用物化库改一个值，整个文件的缩进、空行、数字写法、转义选择都会变，code review 里你看到 800 行 diff，实际只改了一个 `true`。

```moonbit
let src = "{\n  \"name\":  \"svc\",\n  \"port\":  8080,\n  \"debug\": false\n}"
let doc = @core.Doc::parse_string(src)
let out = doc.set_pointer_string("/debug", "true")
println(@utf8.decode_lossy(out))
// {
//   "name":  "svc",
//   "port":  8080,
//   "debug": true
// }
```

`"name":  "svc"` 里的双空格、每行两格缩进、字段顺序，全部原样。改动是**字节级最小**的，diff 是一行。

### 场景四：JSON Pointer 查询（RFC 6901）

不物化整棵树也能导航。`get_pointer("/a/b/2")` 沿着节点竞技场走，每一步都是 `O(成员数)` 的链表扫描，不分配中间对象。

```moonbit
let doc = @core.Doc::parse_string(
  "{\"users\":[{\"name\":\"ada\"},{\"name\":\"lin\"}]}",
)
println(doc.get_pointer("/users/1/name").unwrap().as_string().unwrap())  // lin
println(doc.has_pointer("/users/9"))                            // false
```

转义按 RFC 6901 处理：`~1` → `/`，`~0` → `~`（顺序不能反）。数组下标拒绝前导零（`/01` 不是 `/1`）。

---

## 5. API

### 解析

| 函数 | 说明 |
| --- | --- |
| `Doc::parse(src : Bytes) -> Doc raise ParseError` | 用默认选项解析 |
| `Doc::parse_string(text : String) -> Doc raise ParseError` | 同上，收 `String` |
| `Doc::parse_with(src : Bytes, opts : Options) -> Doc raise ParseError` | 指定上限与开关 |

`Options::new(max_depth?, reject_duplicate_keys?, validate_utf8?)`，默认 `512 / false / true`。

### 文档

| 函数 | 说明 |
| --- | --- |
| `Doc::root() -> Value` | 根节点 |
| `Doc::node_count() -> Int32` | 节点总数（含容器与叶子） |
| `Doc::max_depth() -> Int32` | 最大嵌套深度（标量为 0） |
| `Doc::bytes() -> Int32` / `to_bytes() -> Bytes` | 源字节长度 / 源字节（**绝对原文**，永远一字不差） |
| `Doc::to_string() -> String` | 从节点重建，**紧凑**输出。节点内容是其原文 span（数字拼写、转义、键顺序原样），但空白不属于节点、会被压掉 |
| `Doc::to_pretty_string(indent? : Int32) -> String` | 美化输出，默认 2 空格 |
| `Doc::is_verbatim() -> Bool` | 本次 `to_string()` 是否恰好等于原文（等价于“源里没有任何节点之外的字节”） |

### 值

| 函数 | 说明 |
| --- | --- |
| `kind()` / `is_object()` / `is_array()` / `is_string()` / `is_number()` / `is_null()` | 类型判断 |
| `as_bool() -> Bool?` | |
| `raw() -> BytesView` | 原文视图，**零拷贝** |
| `span() -> Span` | `[start, end)` 字节区间 |
| `string_bytes() -> BytesView?` | 字符串内容视图（不含引号，未反转义） |
| `as_string() -> String?` | 反转义后的字符串（此时才分配） |
| `number_text() -> String?` / `as_double() -> Double?` / `as_int64() -> Int64?` / `as_int() -> Int32?` | 数字的四种读法 |
| `len() -> Int32` / `at(Int32) -> Value?` / `key() -> String?` / `get(String) -> Value?` | 容器访问 |
| `key_bytes()` / `key_span()` / `children() -> Array[Value]` | 键的视图与子节点遍历 |

### 指针与编辑

| 函数 | 说明 |
| --- | --- |
| `pointer_segments(pointer) -> Array[String] raise ParseError` | 单独的分段器 |
| `Doc::get_pointer(pointer) -> Value? raise ParseError` | 查询，不存在返回 `None` |
| `Doc::has_pointer(pointer) -> Bool raise ParseError` | 是否存在 |
| `Doc::set_pointer(pointer, value : Bytes) -> Bytes raise ParseError` | 替换，返回新文档字节 |
| `Doc::set_pointer_string(pointer, value : String) -> Bytes raise ParseError` | 同上，收 `String` |
| `Doc::remove_pointer(pointer) -> Bytes raise ParseError` | 删除成员/元素，连同分隔逗号 |

### 错误

`ParseError` 是 `suberror`，带 `kind`、`offset`（字节）、`line`、`column`。行号是**按需计算**的——只在构造错误时扫一遍前缀，成功路径不付这个代价。

`ErrorKind`（15 种，每种都有测试覆盖）：

| 变体 | 显示文案 |
| --- | --- |
| `UnexpectedEnd` | `unexpected end of input` |
| `ExpectedValue` | `expected a value` |
| `ExpectedKey` | `expected a string key` |
| `ExpectedColon` | `expected ':' after a key` |
| `ExpectedCommaOrEnd` | `expected ',' or the end of the container` |
| `TrailingContent` | `trailing content after the document` |
| `InvalidNumber` | `malformed number` |
| `InvalidEscape` | `unknown escape sequence` |
| `InvalidUnicodeEscape` | `malformed \u escape` |
| `ControlByteInString` | `unescaped control byte in a string` |
| `UnterminatedString` | `unterminated string` |
| `InvalidUtf8` | `invalid UTF-8` |
| `DuplicateKey` | `duplicate object key` |
| `DepthExceeded` | `nesting deeper than the configured limit` |
| `InvalidPointer` | `not a JSON Pointer` |

```moonbit
let e = try { @core.Doc::parse_string("{\"a\":1,}") |> ignore; "" } catch { e => e.message() }
println(e)   // 1:8: expected a string key (byte 7)
```

尾逗号被报告为"期待一个键"，因为 `,` 之后的合法后继**只有** `"key"` 或 `}`；读者在第 7 个字节看到的是 `,` 之后的位置，此处语法只允许键。分成 `ExpectedKey` 而不是单造一个 `TrailingComma`，是因为对它做修复的人关心的是"这里该放什么"，而不是"你猜我想干什么"。

---

## 6. 命令行

CLI 是内核的四个能力的直白展示，同时也是一份"库能做什么"的可执行文档：

```bash
moon run cmd/main -- check  '{"a":[1,2],"b":{"c":true}}'
# ok: 6 nodes, depth 2, 26 bytes, verbatim=true

moon run cmd/main -- stats  '{"a":[1,2],"b":{"c":true}}'
# kind: object
# members: 2
# nodes: 6, depth: 2
#   a: array
#   b: object

moon run cmd/main -- get    '{"a":[1,2]}' /a/1
# number: 2

moon run cmd/main -- set    '{"a":  1,   "b": {"x":[true]}}' /b '{"x":[false]}'
# {"a":  1,   "b": {"x":[false]}}

moon run cmd/main -- pretty '{"a":1,"b":[true,null]}'
# {
#   "a": 1,
#   "b": [
#     true,
#     null
#   ]
# }
```

`set` 那条命令的输出里 `"a":  1,   ` 的三空格是本项目最好的自我介绍。

> Git Bash / MSYS 会把 `/a/1` 这类参数当路径转换掉。在这些 shell 里先 `export MSYS_NO_PATHCONV=1`，或改用 `cmd`/`PowerShell`。

### 端到端示例

`examples/tour` 把四个场景串起来跑一遍，输出可以直接核对（**不是**打印项目名那种演示）：

```bash
moon run examples/tour
```

```
[1] a document nobody wants to read recursively
  depth: 20000
  nodes: 20000
  bytes back: 40000
  under the default limit (512): refused: 1:513: nesting deeper than the configured limit (byte 512)

[2] a number that does not fit in anything convenient
  kind: number
  as_int64: None
  as_double: 12345678901234567000
  number_text: 12345678901234567890
  raw bytes: 12345678901234567890

[3] changing one value without touching the rest
{
  "name":  "svc",
  "port":  8080,
  "debug": true
}
  bytes before: 55
  bytes after: 54

[4] reaching into a document without materialising it
  /users/1/name -> string "lin"
  /n -> number 2
  /users/9 -> (nothing)
  /a~1b -> 1
```

每一行都是伪装成输出的断言：数字变了就是内核变了。

`set` 那条命令的输出里 `"a":  1,   ` 的三空格是本项目最好的自我介绍。

---

## 7. 基准

### 方法

`bench/main` 生成 12000 条同构记录（`1.62 MiB`），对比三件事：

1. **解析**：`@core.Doc::parse` vs `@core.json.parse`
2. **写回**：`doc.to_string()` vs `@json.stringify`
3. **查询**：5 次指针查找的总耗时（仅 jsonspine，因为没有可比对象）

计时用 `@env.now()`，每项跑固定次数取平均。语料在进程内生成，不含 I/O。

### 结果（wasm-gc，`moon 0.1.20261126`，一次典型运行）

```
corpus: 1.6178 MiB, 12000 records
--- parse ---
jsonspine   15.4 ms/run   105.1 MiB/s
core json   26.8 ms/run    60.4 MiB/s
--- write ---
jsonspine   10.8 ms/run   149.8 MiB/s
core json   15.4 ms/run   105.1 MiB/s
--- lookup ---
jsonspine: 55 µs for 5 pointer lookups   (≈11 µs/次)
--- deep nesting ---
jsonspine: 8 ms for 100 000 nested arrays
```

解析 **1.74×**、写回 **1.43×**。快的原因是省掉了物化和重排；`to_string` 尤其明显，因为它本质是一次 `memcpy`，而 `stringify` 要遍历 `Json` 枚举并重新转义每个字符串。

绝对值会随机器波动（同一台机器上 parse 在 15–16 ms 之间跳），相对关系稳定。上面是一个有代表性的样本，不是最好的一次。

### 为什么不该只看这个数字

吞吐优势是副产品，不是目标。真正的差异在**这三件事做不到的地方**：

- 深嵌套：混合读者的每字节成本随深度上升（§4 场景一，10 万层差 3 倍）
- 逐字节往返：物化读者的输出必然被规范化（§4 场景二）
- 最小 diff：物化读者改一个值等于重排整个文件（§4 场景三）

一个诚实的边界：**如果你要的是"文档里的数据"，简单场景下 `core/json` 更省事**——它有现成的 `Json` 枚举、模式匹配、和序列化派生。`jsonspine` 换的不是性能，是"文档身份"这件事。

### 复现

```bash
moon run bench/main --target wasm-gc     # 吞吐、查询、深嵌套
moon run bench/deep --target wasm-gc -- 100000 core    # 深嵌套：core/json
moon run bench/deep --target wasm-gc -- 100000 spine   # 深嵌套：jsonspine
```

数字会随机器波动，量级与相对关系应当稳定。

---

## 8. 与 mooncakes.io 上相近包的差异

发布前逐个查过 mooncakes.io 上的 JSON 相关包（`moonbitlang/core/json`、`tonyfettes/encoding`、`maria/json`、`bzy-debug` 系列等）。结论：**没有包同时提供"零拷贝 + 非递归 + 原位编辑"这三件事**。

| 能力 | `core/json` | 典型第三方 JSON 包 | **jsonspine** |
| --- | --- | --- | --- |
| 物化 `Json` 枚举 | ✅ | ✅ | ❌（设计如此） |
| 零拷贝取值（`BytesView` 视图） | ❌ | ❌ | ✅ |
| 非递归解析 | ⚠️ 混合：128 层以内递归，超出切 `stack_safe_parse` 显式栈 | ❌（纯递归） | ✅ 单一路径，无预算 |
| 逐字节 verbatim 往返 | ❌ | ❌ | ✅ |
| 精确整数（超 `Int64` 明确返回 `None`） | 部分 | 部分 | ✅（不截断、不静默转 double） |
| 原位编辑（最小字节 diff） | ❌ | ❌ | ✅ |
| JSON Pointer (RFC 6901) | ❌ | 少见 | ✅ |
| `Json` 枚举的便捷模式匹配 | ✅ | ✅ | ❌（用 `kind()` + 访问器） |

表里有两个 ❌ 是**故意的**：不物化是这个库的成立条件。如果你的场景需要 `Json` 枚举做模式匹配，用 `core/json`；如果你需要"文档本身"被尊重，用这个。

---

## 9. 测试

```bash
moon test --target wasm-gc
moon test --target js
```

**70 个测试，三个目标全通过**（`wasm-gc`、`js` 本地可复现，`native` 在 CI 的 gcc 15.2 下跑）。分布：

| 文件 | 覆盖 |
| --- | --- |
| `core/conformance_test.mbt` | **89 份一致性文档**：42 份必须接受、47 份必须拒绝；另有两组交叉验证（每份接受文档读-写-读一致；每份接受文档与 `@json.parse` 的值相等） |
| `core/parse_test.mbt` | 标量、空白、嵌套、空容器、数字原样保留、超 double 整数、转义解码、BOM 拒绝、单引号拒绝、重复键、节点数/深度、逐字节往返 |
| `core/error_test.mbt` | 15 种 `ErrorKind` 逐一断言到**文案**（不是只断言“报错了”）；行号列号定位；非法 UTF-8（`Bytes::from_array` 构造）；`01` 必须报 `malformed number` 而不是 `trailing content` |
| `core/encode_test.mbt` | 紧凑/美化输出、数字拼写保留、读-写-读一致、`is_verbatim` |
| `core/pointer_test.mbt` | 分段、空 token、`~0`/`~1` 转义、不存在的路径 |
| `core/patch_test.mbt` | 原位编辑保留其它字节；数组元素、容器、根替换；非法替换被拒；不存在路径被拒；删除首/末/唯一成员；源文档不被修改 |
| `core/depth_test.mbt` | 10 万层数组与对象；默认上限 512 生效 |

一致性表是**数据而不是散文**——加一条用例是加一行字符串。这些用例覆盖的是"一个读者迟早会被喂到"的边界，包括 `1e400`（接受，溢出为 infinity）、`01`（拒绝，前导零）、`"a\tb"`（拒绝，未转义控制字符）、`[1,]`（拒绝，尾逗号）、`{"a":1,"a":2}`（接受，除非开启 `reject_duplicate_keys`）。

### CI

`.github/workflows/ci.yml` 跑五件事：

1. `moon check --deny-warn` —— 零告警是硬门槛
2. `moon build --release`
3. `moon test --target wasm-gc`
4. `moon test --target js`
5. `moon fmt --check` + `moon info`（接口快照，防止公开 API 意外变动）

---

## 10. 复现检查清单

```bash
# 1. 工具链
moon version --all

# 2. 静态检查（零告警）
moon check --deny-warn

# 3. 构建
moon build --release

# 4. 测试（本地两个目标；native 需要 C 编译器，见 §3）
moon test --target wasm-gc
moon test --target js
# 若本机有 gcc / clang，再跑第三个目标：moon test --target native

# 5. 格式与接口快照
moon fmt --check
moon info

# 6. CLI
moon run cmd/main -- check '{"a":[1,2],"b":{"c":true}}'

# 7. 基准
moon run bench/main --target wasm-gc

# 8. 深嵌套对照（两种读取器的每字节成本）
moon run bench/deep --target wasm-gc
```

全部命令在仓库根目录执行，无外部数据依赖，无网络依赖。

---

## 11. 已知边界

诚实列出没做和做不到的：

- **不是 `Json` 的替代品。** 不提供 `Json` 枚举、不提供序列化派生。要模式匹配就用 `core/json`。
- **编辑是"替换字节"，不是"编辑树"。** 一次 `set_pointer` 返回一份新 `Bytes`，旧 `Doc` 不变。连续改 N 个字段要重新解析 N 次；本库没有提供可变的 `Doc`。
- **`remove_pointer` 只删容器成员。** 删根节点会报错（一份文档不能没有根）。
- **不保留注释。** JSON 没有注释。`// comment` 在值的位置被拒绝为 `expected a value`，`{"a":1} // x` 在文档后出现多余内容被拒绝为 `trailing content after the document`。这不是缺陷，是严格性。
- **深嵌套上不要指望碾压 `core/json`。** 它是混合设计，10 万层也读得下来；差距在成本（10 万层约 3 倍），在 1 万层以内基本持平。§4 场景一有实测表。
- **`to_pretty_string` 会重排。** 它是"美化"不是"编辑"，输出是重新生成的。想要最小 diff 就用 `set_pointer`，不要用 pretty。
- **`native` 在 Linux（gcc 15.2）与 Windows（MSVC 14.52）下验证过，macOS 没有**。CI 里 `verify (native)` 用 gcc、`native on MSVC (windows)` 用 Visual C++，两者都跑通全部 70 个测试；macOS 的 Apple clang 不在矩阵里。开发机是 Windows 且没装 C 工具链，所以本地只有 `wasm-gc` 与 `js` 可复现。
- **重复键默认接受**（RFC 8259 允许），要拒绝需显式 `Options::new(reject_duplicate_keys=true)`。两种行为都有测试。

---

## 12. 来源与许可证

本项目为 **MoonBit Hackathon 2026** 参赛作品，代码为原创实现。

规范依据：

- [RFC 8259](https://www.rfc-editor.org/rfc/rfc8259) — JSON 数据交换格式
- [RFC 6901](https://www.rfc-editor.org/rfc/rfc6901) — JSON Pointer
- [RFC 3629](https://www.rfc-editor.org/rfc/rfc3629) — UTF-8（用于 `utf8_sequence_len` 的区间校验）

依赖：

- `moonbitlang/core`（`string`、`encoding/utf8`、`json`（仅测试）、`env`（CLI/基准））—— Apache-2.0

许可证：[Apache License 2.0](LICENSE)。

`core/json` 仅作为**测试对照**与**基准对照**引入，未被复制或修改其实现。`bench/deep` 比较的是两种读取器在深文档上的**成本**——它是混合设计（递归快路径 + `stack_safe_parse` 兜底），能读 10 万层，这一点在 README 里也写明了。

---

## 13. 目录

```
core/            库本体（零依赖，除 core 标准库）
  types.mbt      ValueKind / ErrorKind / ParseError / Options / Span
  scan.mbt       字节级扫描：字符串、数字、UTF-8 区间校验
  parse.mbt      节点竞技场 + 三态状态机（非递归）
  access.mbt     Value 访问器、反转义、精确数字读取
  encode.mbt     迭代式编码器（verbatim 与 pretty）
  pointer.mbt    RFC 6901
  patch.mbt      原位编辑
  *_test.mbt     70 个测试 / 89 份一致性文档
cmd/main/        CLI：check / stats / get / set / pretty
bench/main/      吞吐、查询、深嵌套基准
bench/deep/      与 core/json 的深嵌套成本对照
```
