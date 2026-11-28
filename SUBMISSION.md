# 申报书 — jsonspine

> 一个零拷贝、非递归、支持原位编辑的 JSON 内核。
> 仓库：https://github.com/TIMI0821/jsonspine ｜ 包：`TIMI0821/jsonspine`（[mooncakes.io](https://mooncakes.io/docs/TIMI0821/jsonspine)）｜ 许可证：Apache-2.0

## 简介

`jsonspine` 把 JSON 文档读成一张**跨度索引**（每条记录是源字节里的一对起止偏移），而不是一棵物化的 `Json` 值树。因此它同时能做到三件物化型读者做不到的事：取值时**不复制**（字符串与数字始终是原文的视图）、解析**不递归**（容器放在显式栈上，深度只受配置限制）、**改一个值不重排文件**（输出 = 源字节 + 被替换的那一段）。

## 方向及通用性

通用基础设施 / 文本格式处理。JSON 是配置、日志、API、数据管道的公共载体，`jsonspine` 提供的是这些场景都要用到的底层能力：解析、导航（RFC 6901 JSON Pointer）、序列化、原位编辑。它不绑定任何上层框架，`core` 包只依赖 `moonbitlang/core` 的 `string` 与 `encoding/utf8`。

## 三个完整使用场景

**一、配置文件的"改一个字段"**

> 面向 **运维与 CI 脚本作者**，接收**一份已存在的、带注释风格缩进与特定键顺序的 JSON 配置文件**，完成**按 JSON Pointer 定位字段并替换其值**，输出**与原文只在该处字节不同的新文件**，用于**在 code review 里看到一行 diff 而不是整文件重排**。现有 `moonbitlang/core/json` 已经解决了解析与取值的全部需要，本项目补充**"保留原文其余字节"这一项它无法直接完成的能力**——物化读者的输出是重新生成的，`1.0` 会变成 `1`、`\/` 会变成 `/`、缩进会被统一。

**二、数字精度不能丢的数据管道**

> 面向 **处理金融/计费/ID 类数据的后端开发者**，接收**含超出 IEEE-754 精度的十进制字面量的 JSON**（如 `12345678901234567890`），完成**读取该数字的原文与精确整数值**，输出**`Int64?` 形式的精确值（超范围返回 `None` 而非截断）与逐字节一致的原文**，用于**把数据原样转发或写回，不引入精度漂移**。现有物化读者已经把数字存成 `Double`（`core/json` 的 `Number(Double, repr~)`），本项目补充**"数字就是文本、近似值按需索取"这一能力**。

**三、深层嵌套文档的安全读取**

> 面向 **日志/图数据/机器生成文档的处理者**，接收**嵌套深度远超常规（万级以上）的合法 JSON**，完成**一次非递归解析并统计结构**，输出**深度、节点数、可原样回写的字节数**，用于**在不调大递归预算、不切换第二套代码路径的前提下处理深文档**。现有 `core/json` 已用"递归 + `stack_safe_parse` 兜底"的混合设计解决了可读性，本项目补充**单一代码路径、每字节成本不随深度上升**这一权衡（实测：10 万层时约 3 倍差距，见 README §4）。

## 核心功能

| 功能 | 公开入口 | 证据 |
| --- | --- | --- |
| 解析（非递归，深度可配） | `Doc::parse` / `parse_string` / `parse_with` | `core/parse.mbt`；`depth_test.mbt` 10 万层 |
| 跨度取值（零拷贝） | `Value::raw` / `span` / `string_bytes` | `core/access.mbt` |
| 精确数字 | `as_int64` / `as_int` / `number_text` / `as_double` | `access.mbt`；`as_int64` 溢出返回 `None` |
| 序列化（紧凑 / 美化） | `to_string` / `to_pretty_string` / `to_bytes` / `is_verbatim` | `core/encode.mbt`（迭代式编码器） |
| JSON Pointer (RFC 6901) | `get_pointer` / `has_pointer` / `pointer_segments` | `core/pointer.mbt` |
| 原位编辑 | `set_pointer` / `set_pointer_string` / `remove_pointer` | `core/patch.mbt` |
| 严格性选项 | `Options::new(max_depth, reject_duplicate_keys, validate_utf8)` | `core/types.mbt` |
| 15 种具名错误 + 行列定位 | `ParseError` / `ErrorKind` | `error_test.mbt` 逐一断言文案 |
| 可运行示例 | `moon run examples/tour`、`moon run cmd/main -- ...` | 输出可逐行核对 |
| 基准 | `moon run bench/main`、`moon run bench/deep -- <depth> <reader>` | README §7、§4 |

## 原创 / 参考说明

**原创实现**。跨度索引的 lane 布局、三态状态机、迭代式编码器的 `descend` 标志、原位编辑的逗号裁剪规则，均为本项目自行设计，未移植任何上游代码。

**参考而非移植**的三处：JSON 文法与数字语法依据 RFC 8259；指针转义规则依据 RFC 6901；UTF-8 首字节区间校验依据 RFC 3629。

`moonbitlang/core/json` 被引入**仅用于测试与基准**：一致性测试用它作为独立参照实现（每份接受文档与之比较值是否相等），基准用它作为对照。它的实现未被复制、修改或包一层接口充数——README §4 与 §8 明确列出了它的能力，包括本项目**做不到**的部分（`Json` 枚举的模式匹配、序列化派生）与它**同样能做到**的部分（深嵌套读取、大整数打印、键顺序保留）。

## 上游来源与许可证

- 项目本体：原创，Apache License 2.0（仓库内 `LICENSE`、`NOTICE`）。
- 依赖：`moonbitlang/core`（`string`、`encoding/utf8`、`builtin`、`env`），Apache License 2.0，https://github.com/moonbitlang/core 。
- 测试/基准对照：`moonbitlang/core/json`，Apache License 2.0，仅用于交叉验证与性能对照，未参与运行时。
- 无第三方源码 vendored 进仓库，无未声明授权的测试素材。

## 相近项目核查

核查日期 2026-11-28，逐项在 https://mooncakes.io 检索并阅读其公开接口：

| 相近包 | 能力 | 本项目新增 |
| --- | --- | --- |
| `moonbitlang/core/json` | 物化 `Json` 枚举、模式匹配、序列化派生、混合深度策略 | 零拷贝取值、原位编辑、单一非递归路径 |
| `tonyfettes/encoding`、`maria/json` 等第三方 JSON 包 | 同样是物化的解析 + 编码 | 同上；且本项目不依赖它们 |
| 检索结论 | 未见提供"跨度索引 + 原位编辑"组合的包 | 差异点是**文档身份被保留**，而非吞吐 |

## 完整 GitHub 链接

https://github.com/TIMI0821/jsonspine

## 发布状态

- 已发布：`TIMI0821/jsonspine@0.1.0`，2026-11-28，mooncakes.io 返回 `200 OK`。
- 独立调用已验证：在仓库之外的目录 `moon new` + `moon add TIMI0821/jsonspine`，import 后编译运行，输出见 `EVIDENCE.md`（无任何本地路径依赖）。

## 本期已完成 / 后续计划（如初审需要区分）

- **已完成**：`core` 全部 API、70 个测试（`wasm-gc` / `js` / `native` 三个目标通过）、CLI、端到端示例、两个基准、CI（五个 job，含 Linux+gcc 与 Windows+MSVC 两条 native 链路）、README、LICENSE/NOTICE、发布到 mooncakes.io、独立项目调用验证、空目录从 GitHub 复现。
- **本期计划**：`native` 的 macOS（Apple clang）补验。Linux + gcc 15.2 与 Windows + MSVC 14.52 都已在 CI 跑通全部测试；CI 矩阵里没有 macOS runner，这条如实写在 `EVIDENCE.md` 里。
