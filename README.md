# WorkBuddy 工作台 · workbuddy-workbench

纯本地、配置驱动的个人工作台：一个 HTML 页面 + macOS 桌面壳（Pake/Tauri）。
不需要服务器、账号、登录；除主动查询本机额度接口外不联网。仅供自己使用。

## 页面

| 视图 | 内容 |
| --- | --- |
| 签到控制台 | 本机自动签到日志、定时任务、成长中心待办（可导入日志） |
| AI 工作台 / Harness | 会话 + 插件 + 专家的布局 demo |
| Agent 任务看板 | 人机派工 / 进行中 / 待验收 |
| **AI 仪表盘** | 三个 Agent 真实额度 + 近 7/30 天用量 + 全量模型分布 |
| 个人起始页 | 焦点、待办、日程 |
| 关于与复刻 | 形态与数据说明 |

AI 仪表盘的两个重点模块都是真实数据，且**统计所有来源的模型，不只 WorkBuddy**：

- **近 7 天用量**：按天的模型请求数，按来源堆叠；可切 7 / 30 天，没有记录的天就是 0，不补插值。
- **模型分布**：全量可读历史里出现过的所有模型（WorkBuddy 的「均衡 / 极致」、Codex 的 `gpt-6.x` / `codex-auto-review` 等），按请求次数占比，并标注所属 Agent。

## 快速开始

依赖：

- macOS + Python 3.10+（脚本默认 `/usr/local/bin/python3`）
- `zstd`：读取 Codex 的 `.jsonl.zst` 会话归档（`brew install zstd`）
- 仅打包桌面壳时：Node/npm + `pake-cli`
- 可选数据源：本机 `codex-eink` 的 8090 服务、`88lin/workbuddy-auto-signin` 签到脚本

```bash
git clone git@github.com:124770049/workbuddy-workbench.git
cd workbuddy-workbench
cp live.example.js live.js       # 脱敏示例数据；跑 ./build.sh 会用本机真实数据覆盖
./build.sh                       # 刷新本机数据 + 生成自包含 dist/index.html
open index.html                  # 浏览器直接预览（config.js 是外链，改完刷新即可）
./build.sh --app                 # 重新打包 Workbench.app 并安装到 ~/Applications
./build.sh --app --open          # 打包后直接打开
```

`index.html` 与 `config.js` 可以直接用浏览器打开；`dist/index.html` 是把数据内联后的自包含版本，供 Pake 打包使用。

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `index.html` | 通用渲染器：菜单、视图、卡片、图表、实时刷新、待办/看板/聊天交互 |
| `config.js` | **唯一配置源**：菜单、视图、指标、卡片、文案都在这里 |
| `live.example.js` | 脱敏示例数据快照，clone 后复制成 `live.js` |
| `live.js` | `sync-live.py` 生成的本机真实数据（不提交） |
| `sync-live.py` | 汇总 8090 服务、签到日志、只读余额、WAL 活跃状态、模型用量 |
| `wb-balance.py` | 只读查询 WorkBuddy 实时积分余额（复用签到脚本鉴权，绝不签到 / 领奖） |
| `wb-usage.py` | 扫描本机会话记录，产出 `usage.json`（不提交） |
| `build.sh` | 同步数据 → 内联生成 `dist/` → 可选 Pake 打包并安装 |
| `make-icon.py` / `workbench.icns` | 桌面图标，脚本可重新生成 |
| `dist/` | 构建产物（不提交） |

## 改配置

`config.js` 里 `window.WB_CONFIG` 是唯一配置源。支持的块类型：
`metrics` / `cards` / `agents` / `usage` / `chat` / `board` / `footnote`。

- 加视图：在 `navGroups` 加菜单项，在 `views` 加一段 `blocks`
- 加减指标 / 卡片 / 文案：直接改对应 block
- 改完浏览器刷新 `index.html` 立即生效；**要进入桌面壳必须 `./build.sh --app` 重新打包**

## 数据链路

四个本机端点（由 `codex-eink` 的 8090 服务提供，已开启 CORS 与 Private-Network 预检头）：

| 端点 | 数据 |
| --- | --- |
| `/json?page=0` | Codex 额度（wham/usage） |
| `/json?page=1` | Trae CN 积分与套餐用量 |
| `/workbuddy?live=1` | 签到日志明细 + 只读实时余额 |
| `/usage` | 跨 Agent 用量与模型分布（`?refresh=1` 强制重新采集） |

`wb-usage.py` 的统计口径：

- 一次「模型请求」= WorkBuddy 一个 `conversationRequestId` / Codex 一个 `thread_turns` turn
- WorkBuddy 积分来自 `~/.workbuddy/workbuddy.db` 的 `session_usage.credit_json`（真实消耗）
- Codex 模型名来自 `~/.codex/sessions/**/*.jsonl.zst` 的 `turn_context.model`，token 来自逐 turn 的 `token_usage_record`
- 归档未覆盖的近期 turn 归入「未记录模型」，不猜测模型名；`threads.tokens_used` 是累计计数，不当作单次 token
- **Trae CN 会话明细存于加密数据库，无法按模型统计**，页面如实标注、不计入模型分布；其额度看上方 Trae 卡片
- 各平台积分口径不同，不跨平台相加

页面默认展示打包时的快照（离线可用），点「实时刷新」并行请求四个端点；用量模块另有「重新采集」按钮强制重扫本机会话记录。

## 隐私 / 不要提交

`.gitignore` 已排除：`live.js`、`usage.json`、`dist/`、`*.app`、备份目录、预览截图、`__pycache__`。
这些文件含本机真实余额、会话记录与路径，**不要手动 `git add -f`**。

另外 `~/Library/Application Support/workbuddy-auto-signin/` 下的 `accounts/`、`ca-bundle.pem`、`signin.py` 以及任何登录凭据/证书都不在本仓库，也不要放进来。

## 修改与上传

```bash
git add -A
git commit -m "改了 AI 仪表盘"
git push
```

仓库使用 SSH remote，本机需已配置 GitHub SSH key。

## 排错

- 页面显示「暂无数据」：跑 `./build.sh` 生成 `live.js`；或先 `cp live.example.js live.js`
- 实时刷新失败：确认 8090 服务在运行且带 CORS 头；离线时自动显示打包快照
- 打包后还是旧内容：`config.js` 改动必须 `./build.sh --app` 重新打包
- 找不到 zstd：`brew install zstd`；缺它只会让 Codex 归档模型名不可用，用量仍按 turn 统计
