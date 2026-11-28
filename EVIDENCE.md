# 承诺 → 证据

自查标准建议维护一张"申报承诺 / 实现位置 / 可执行验证 / 已交付版本"的表。这里是本项目的版本。
它是内部核验工具：任何一行如果只有"计划支持"而没有可执行验证，就说明还没交付。

工具链：`moon 0.1.20261126 (ccd306a)` / `moonc v1.0.0-rc1+3c0520448`。全部命令在仓库根目录执行。

| # | 申报承诺 | 实现位置 | 可执行验证及预期结果 | 交付版本 |
| --- | --- | --- | --- | --- |
| 1 | 非递归解析，深度只受配置限制 | `core/parse.mbt`（三态状态机 + 显式容器栈） | `moon run examples/tour` → `depth: 20000`；`moon run bench/deep --target wasm-gc -- 100000 spine` → `depth 100000` | 0.1.0 |
| 2 | 零拷贝取值 | `core/access.mbt`（`raw` / `string_bytes` / `key_bytes` 返回 `BytesView`） | `moon run examples/tour` → `raw bytes: 12345678901234567890`，无中间字符串 | 0.1.0 |
| 3 | 精确整数，超范围不截断 | `core/access.mbt`（`parse_i64` 逐位溢出检查） | `moon run examples/tour` → `as_int64: None` 且 `number_text: 12345678901234567890` | 0.1.0 |
| 4 | 逐字节往返（紧凑文档） | `core/encode.mbt`（`emit` 写原始 span） | `moon run cmd/main -- check '{"a":1,"b":2}'` → `verbatim=true`；带空白的同类输入 → `verbatim=false`（语义见 README §4） | 0.1.0 |
| 5 | 美化输出 | `core/encode.mbt`（`to_pretty_string`） | `moon run cmd/main -- pretty '{"a":1,"b":[true,null]}'` → 两空格缩进的多行输出 | 0.1.0 |
| 6 | JSON Pointer (RFC 6901)，含 `~0`/`~1` | `core/pointer.mbt` | `moon run examples/tour` → `/a~1b -> 1`、`/c~0d -> 2`、`/users/9 -> (nothing)` | 0.1.0 |
| 7 | 原位编辑，保留其余字节 | `core/patch.mbt`（span 拼接） | `moon run cmd/main -- set '{"a":  1,   "b": {"x":[true]}}' /b '{"x":[false]}'` → `{"a":  1,   "b": {"x":[false]}}`，三空格仍在 | 0.1.0 |
| 8 | 删除成员连带处理逗号 | `core/patch.mbt`（`remove_pointer` 三种裁剪） | `moon run examples/tour` → 删除 `/port` 后结果仍是合法 JSON；`patch_test.mbt` 覆盖首/中/末/唯一成员 | 0.1.0 |
| 9 | 非法替换被拒绝 | `core/patch.mbt`（先 `parse_with` 校验替换值） | `patch_test.mbt`："a replacement that is not JSON is refused" | 0.1.0 |
| 10 | 15 种具名错误 + 行列定位 | `core/types.mbt` | `moon test --target wasm-gc`；`error_test.mbt` 逐条断言文案，含 `1:8` 形式的位置 | 0.1.0 |
| 11 | 前导零报 `malformed number` | `core/scan.mbt` | `moon run cmd/main -- check '01'` → `refused: 1:2: malformed number (byte 1)` | 0.1.0 |
| 12 | 增量 UTF-8 校验（RFC 3629 区间） | `core/scan.mbt`（`utf8_sequence_len`） | `error_test.mbt`："invalid UTF-8 is refused"（`0xFF` 与截断序列）；`validate_utf8=false` 可关闭 | 0.1.0 |
| 13 | 严格性可配 | `core/types.mbt`（`Options`） | `depth_test.mbt` 默认上限 512；`error_test.mbt` 重复键可拒绝 | 0.1.0 |
| 14 | 与参照实现值一致 | `core/conformance_test.mbt` | `moon test` → 42 份接受文档逐份与 `@json.parse` 比值相等 | 0.1.0 |
| 15 | 三个声明目标都通过 | CI matrix + 本地 | `moon test --target` 分别为 `wasm-gc` / `js`（本地与 CI）、`native`（CI：gcc 15.2 与 MSVC 14.52 各一遍）→ 各 70 passed | 0.1.0 |
| 16 | CI 覆盖检查、构建、测试 | `.github/workflows/ci.yml` | Actions 五个 job：三个目标 `test`、`native` 另加 Windows/MSVC、`fmt --check`、`moon info` 全绿 | 0.1.0 |
| 17 | 可运行示例 | `examples/tour`、`cmd/main` | `moon run examples/tour` → 四段可逐行核对的输出 | 0.1.0 |
| 18 | 性能主张有测量方法 | `bench/main` | `moon run bench/main --target wasm-gc` → parse / write / lookup / deep 四组数字 | 0.1.0 |
| 19 | 深嵌套成本对照 | `bench/deep` | `moon run bench/deep --target wasm-gc -- <depth> <spine\|core>` | 0.1.0 |
| 20 | 发布到 mooncakes.io 并可被独立项目调用 | `moon.mod` | `moon add TIMI0821/jsonspine` 后在新项目中 import 并运行 | 0.1.0 已发布，见下方 |

## 明确未交付 / 不承诺

| 项 | 状态 | 说明 |
| --- | --- | --- |
| `native` 在 macOS 下 | 未验证 | Linux（gcc 15.2）与 Windows（MSVC 14.52）都已跑通全部测试；CI 矩阵没有 macOS runner。README §11 已写明 |
| `Json` 枚举与序列化派生 | 不做 | 设计取舍，README §8 与 §11 明确列出 |
| 可变 `Doc`（连续修改不重新解析） | 不做 | 每次 `set_pointer` 返回新 `Bytes`；README §11 已写明 |
| 注释保留 | 不做 | JSON 无注释，`//` 被拒绝；README §11 已写明 |

## 独立复现记录

按验收第 4 项"别人也能用"的要求，在一个**空目录里从 GitHub 重新克隆**并只照 README 执行。
记录时间 2026-11-28，克隆目标 `git@github.com:TIMI0821/jsonspine.git`。

| 命令 | 结果 |
| --- | --- |
| `git clone` | 取到完整提交历史，工作区无 `_build`、无本地残留 |
| `moon check --deny-warn` | `Finished. moon: ran 148 tasks` ，0 告警 |
| `moon build --release --deny-warn` | 4 个可执行文件：`cmd/main`、`examples/tour`、`bench/main`、`bench/deep` |
| `moon test --target wasm-gc` | `Total tests: 70, passed: 70, failed: 0` |
| `moon test --target js` | `Total tests: 70, passed: 70, failed: 0` |
| `moon run examples/tour` | 四段输出与 README 中记录的一致 |
| `moon fmt --check` | 无差异 |
| `moon info` 后再 `git status` | 接口快照无差异（仓库内的 `.mbti` 是最新的） |

CI 侧同时验证（[run 46109454426](https://github.com/TIMI0821/jsonspine/actions/runs/46109454426)）：
`verify (wasm-gc)`、`verify (js)`、`verify (native)`、`native on MSVC (windows)`、`format and interface`
五个 job 全部通过，日志里能看到四份 `70 passed`、`moon build --release` 的产物清单，以及 CLI 的真实输出。

### `native` 目标（本机无 C 编译器，改由 CI 覆盖）

开发机是 Windows 且**没有任何 C 编译器**——`cc`/`gcc`/`clang`/`cl`/`tcc` 全部不存在，也没装 Visual Studio
或 Windows SDK。`moon build --target native` 的报错是：

```
Failed to set C compiler when compiling runtime
no system C compiler found; tried cc, gcc, clang
```

这是机器的属性，不是代码的属性，所以分两步处理：

1. **代码侧**（不需要编译器）：`moon check --target native --deny-warn` → `ran 146 tasks`，0 告警。
   说明没有目标相关的类型错误或告警。
2. **构建与测试侧**：交给 CI 的 `verify (native)` job，`ubuntu-latest` 自带 gcc。

该 job 的日志（`run 46108658753`）：

```
gcc (Ubuntu 15.2.0-16ubuntu1) 15.2.0
GNU ar (GNU Binutils for Ubuntu) 2.46
Build        Finished. moon: ran 44 tasks, now up to date
Test (native) Total tests: 70, passed: 70, failed: 0.
Run the command line  ok: 6 nodes, depth 2, 26 bytes, verbatim=true
Run the command line  {"a":  1,   "b": {"x":[false]}}
```

三件事同时成立：native 下 70 个测试全过；`verbatim=true`（逐字节往返在 C 后端上也成立）；
`set` 的输出里 `"a":  1,` 的三空格仍在（原位编辑不依赖后端）。

**仍未验证的**：macOS（Apple clang）。两个 C 工具链已覆盖——Linux 的 gcc 与 Windows 的 MSVC——
但 macOS 没有跑过，因为 CI 矩阵里没有 macOS runner。

尝试过的旁路记录：`moon` 自带 `~/.moon/bin/internal/tcc.exe`（TCC 0.9.28rc）。把它改名成 `cc.exe` 放进 PATH
后 moon 接受了编译器，但随即要求同一目录下有 `ar`（归档器）而 TCC 不提供，于是放弃——这不是"配不通"，
是"缺一个组件"，补上 MinGW 就能走通，但不是修这条缺口最省的办法。

### `native` 的第二个 C 工具链：Windows + MSVC

Linux 上通过只能说明 gcc 这条路通，说明不了大多数 Windows 用户手上的工具链。所以另起一个
`windows-latest` job：先用 `ilammy/msvc-dev-cmd` 把 Visual C++ 的工具集放进 PATH，再跑同一套
check / build / test / CLI。日志（`run 46109454426`）：

```
VCToolsVersion=14.52.37025
cl=...\VC\Tools\MSVC\14.52.37025\bin\HostX64\x64\cl.exe
link=...\VC\Tools\MSVC\14.52.37025\bin\HostX64\x64\link.exe
Check (warnings are errors)  Finished. moon: ran 146 tasks, now up to date
Build                        Finished. moon: ran 178 tasks, now up to date
Test (native)                Total tests: 70, passed: 70, failed: 0.
Run the command line         ok: 6 nodes, depth 2, 26 bytes, verbatim=true
Run the command line         {"a":  1,   "b": {"x":[false]}}
```

同一个 `70 passed`、同一个 `verbatim=true`、同样保住的三空格。gcc 与 MSVC 各自独立跑通，
说明这些行为来自代码而不是编译器的宽容。

Windows 上没有官方安装脚本（`cli.moonbitlang.com/install/*.ps1` 全部 403），可用的是两个压缩包：
`binaries/latest/moonbit-windows-x86_64.zip` 的根目录里就有 `bin/`、`lib/`、`include/`、`share/`，
所以解压目标是 `MOON_HOME` 而不是 `MOON_HOME/bin`；`cores/core-latest.tar.gz` 解开是 `./core/`，
要落到 `MOON_HOME/lib`。这两条写进了 workflow 的注释——解错目的地会得到一个找不到自己标准库的 moon。


## 注册表发布与独立调用验证

### 发布

| 项 | 值 |
| --- | --- |
| 包名 / 版本 | `TIMI0821/jsonspine@0.1.0` |
| 发布时间 | `2026-11-28T04:34:12Z` |
| 校验和 | `47b828ede536274157887774d89b2bd01e720b64bae9f961370e3c72d191ec81`（索引与 API 一致） |
| 许可证 | Apache-2.0 |
| 文档页 | https://mooncakes.io/docs/TIMI0821/jsonspine |
| 仓库 | https://github.com/TIMI0821/jsonspine （public，`main`，22 个提交） |

`moon publish` 收尾输出：

```
validating packaged zip: ...\TIMI0821-jsonspine-0.1.0.zip
extracting packaged zip to ...\mooncake_publish_check9dgD18
running moon check on extracted package
Check passed
Server status: 200 OK
```

值得说明的是它的**双向**校验：先把本地模块打包，再把 zip 解到临时目录重新跑一次 `moon check`。
发布出去的字节和本地通过测试的字节是同一份，不存在"本地能跑、装出来不能跑"的缝隙。

首次尝试曾失败，报 `User mismatch: The username in the module config file (timijson) does not match the authenticated user's username (TIMI0821)`。
模块前缀必须等于账号用户名，改名后通过——这条留在提交 `5062f91` 里，可追溯。

### 独立调用（仓库之外，只从注册表拉取）

在 `D:/my-project/jsonspine-consumer`（与被验证仓库无路径关系）执行：

```bash
moon new jsonspine-consumer
cd jsonspine-consumer
moon add TIMI0821/jsonspine
```

`moon add` 打印 `Downloading TIMI0821/jsonspine@0.1.0`，`moon.mod` 里落下 `import { "TIMI0821/jsonspine@0.1.0" }`，
源码解包到 `.mooncakes/TIMI0821/jsonspine/`。**没有本地路径依赖**，也没有 `replace` 之类的重定向。

调用程序 `cmd/main/main.mbt`（`cmd/main/moon.pkg` 只导入 `TIMI0821/jsonspine/core` 与 `moonbitlang/core/encoding/utf8`）：

```moonbit
const CONFIG : String =
  "{\n  \"name\":  \"orders\",\n  \"port\":  8080,\n  \"debug\": false,\n  \"limits\": {\"qps\": 200}\n}"

fn main {
  let doc = @core.Doc::parse_string(CONFIG)
  let shape = "nodes=" + doc.node_count().to_string()
  println(shape + " depth=" + doc.max_depth().to_string() + " bytes=" + doc.bytes().to_string())

  let port = doc.get_pointer("/port").unwrap()
  let port_line = "port: kind=" + port.kind().name() + " value=" + port.as_int().unwrap().to_string()
  println(port_line)
  let qps = doc.get_pointer("/limits/qps").unwrap()
  println("limits/qps: " + qps.as_int().unwrap().to_string())
  let probe = if doc.has_pointer("/nope") { "found" } else { "absent" }
  println("missing path: " + probe)

  let patched = doc.set_pointer_string("/debug", "true")
  let text = @utf8.decode_lossy(patched)
  println("--- after set /debug = true ---")
  println(text)

  let after = @core.Doc::parse_string(text)
  let flag = after.get_pointer("/debug").unwrap().as_bool().unwrap()
  println("reparse ok: debug=" + flag.to_string())
}
```

`moon run cmd/main` 实测输出：

```
nodes=6 depth=2 bytes=84
port: kind=number value=8080
limits/qps: 200
missing path: absent
--- after set /debug = true ---
{
  "name":  "orders",
  "port":  8080,
  "debug": true,
  "limits": {"qps": 200}
}
reparse ok: debug=true
```

这段输出同时证明三件事：注册表里的包能被外部项目编译运行；`"name":  "orders"` 的双空格在改完 `/debug` 之后仍然在（原位编辑）；改出来的文档能被自己重新读回（`reparse ok`）。

