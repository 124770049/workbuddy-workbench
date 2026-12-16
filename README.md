# WorkBuddy 工作台 · workbuddy-workbench

配置驱动的个人工作台，包含本地 HTML 页面和 macOS 桌面应用。
工作台本身无需注册或登录。实时额度和手动签到使用本机服务。

## 页面

| 视图 | 内容 |
| --- | --- |
| 签到控制台 | 本机自动签到日志、定时任务、成长中心待办（可导入日志，也可点「立即执行签到」手动补跑） |
| **AI 仪表盘** | 三个 Agent 真实额度 + 近 7/30 天用量 + 全量模型分布 |
| **快捷启动** | 一键打开 WorkBuddy / Codex CLI / Codex 桌面端 / Trae CN / 豆包 / 豆包浏览器 / Antigravity；卡片显示安装、版本与运行状态。Antigravity 汉化模块（状态、检查更新、启动中文界面）已并入本页 |
| AI 工作台 / Harness | 三栏工作台：会话列表 + 对话区 + 上下文；会话、提取待办、文档、今日计划和周报。自动化规则与日志可在本页展开 |
| Agent 任务看板 | 待办 / 进行中 / 待验收 / 已完成四列；拖拽、筛选、搜索、详情抽屉（子任务与执行记录）、自然语言新增、近 7 天完成趋势 |
| 个人起始页 | 焦点、待办、日程（焦点与勾选存本机） |
| 账号管理 | 在桌面端管理登录账号、密码和 TOTP，网页版验证器使用独立窗口 |
| 关于与复刻 | 数据来源与统计口径、刷新说明、桌面端与隐私说明 |

AI 仪表盘的两个重点模块都是真实数据，且**统计所有来源的模型，不只 WorkBuddy**：

- **近 7 天用量**：按天的模型请求数，按来源堆叠；可切 7 / 30 天，没有记录的天就是 0，不补插值。
- **模型分布**：全量可读历史里出现过的所有模型（WorkBuddy 的「均衡 / 极致」、Codex 的 `gpt-6.x` / `codex-auto-review` 等），按请求次数占比，并标注所属 Agent。

## 账号管理

桌面端的「其他 → 账号管理」使用 macOS 系统验证解锁。每个账号的登录名、密码和 2FA 设置作为一条记录保存在钥匙串，五分钟后自动锁定。切到其他页面会清除当前显示的密码和验证码，解锁期间返回时可以继续选择账号。

如果 macOS 尚未授权当前安装包读取某条记录，列表会显示「待授权账号」。选中该记录后点「授权访问」，在系统窗口中确认。授权后的密码查看和验证码刷新会复用当前解锁会话，后台操作不会打开钥匙串授权窗口。

- 密码可临时显示或复制。编辑时留空可保留原值，也可明确清除已保存的密码或移除 2FA。
- 2FA 支持 Base32 设置密钥、`otpauth://totp/` 链接和二维码图片。验证码按账户的周期在本机计算，可查看倒计时和复制。
- 「网页版验证器」在系统默认浏览器打开 BaseToolbox 的 HTTPS 页面，与 Workbench 的账号库隔离。
- 在浏览器直接打开 `index.html` 仍可预览和使用原有网页功能。账号库使用 `Workbench.app`。

## 本地工作区（可交互，不是 demo）

AI 工作台、任务看板和个人起始页都是能实际录入内容的本地页面：

- **会话**：左侧可切换、新建、重命名、删除；输入框 Enter 发送（Shift+Enter 换行）。默认使用本机模板。桌面端按需勾选「在线模型」，可单独选择是否附带最近消息或看板任务。新开的工作台默认在本机处理。
- **模式**：自动按关键词路由，也可手动选问答 / 提取待办 / 生成文档 / 周报 / 今日计划；今日计划可打开看板上的原任务。提取待办会解析日期与负责人，生成待办提议卡。
- **产物**：待办提议可单条或全部加入看板，自动带上来源会话与截止时间；文档卡支持复制全文，也可保存到工作台的本机文档列表。
- **看板**：四列可拖拽；卡片显示优先级色条、到期 / 逾期、子任务进度与来源；点卡片打开详情抽屉，可切状态、勾子任务、看执行记录、跳回来源会话；筛选支持关键词、负责人、优先级、只看逾期。
- **自然语言新增**：支持「明天 15:00 评审方案 P1 @我 #产品」这类写法，日期、时间、优先级、负责人、标签都会解析出来。
- **自动化**：每日计划、到期提醒、飞书提取（未接入时跳过）、周报、逾期升级；可开关、可立即运行，每次运行写入日志；工作台打开期间检查定时规则，也会补跑当天错过的执行。
- **持久化**：会话、消息、任务、规则和已保存文档存浏览器 `localStorage`（key `wb-workspace-v2`）；首次运行会自动迁移旧的 `wb-workspace-v1` 会话与任务。`config.js` 里的 sessions / tickets / rules 只是首次打开时的种子。

## 快速开始

依赖：

- macOS + Python 3.10+（脚本默认 `/usr/local/bin/python3`）
- `zstd`：读取 Codex 的 `.jsonl.zst` 会话归档（`brew install zstd`）
- 桌面应用：macOS 11 及以上，打包需要 Xcode Command Line Tools
- 可选数据源：本机 `codex-eink` 的 8090 服务、`88lin/workbuddy-auto-signin` 签到脚本

```bash
git clone git@github.com:124770049/workbuddy-workbench.git
cd workbuddy-workbench
cp live.example.js live.js       # 脱敏示例数据；跑 ./build.sh 会用本机真实数据覆盖
./build.sh                       # 刷新本机数据 + 生成自包含 dist/index.html
open index.html                  # 浏览器直接预览（config.js 是外链，改完刷新即可）
./build.sh --app                 # 重新打包 Workbench.app 并安装到 ~/Applications
./build.sh --app --open          # 打包后直接打开
./build.sh --app --no-install    # 只生成项目目录里的 Workbench.app
```

`index.html` 可直接用浏览器打开。`dist/index.html` 是内联了数据和前端脚本的自包含版本，供桌面应用加载。桌面应用沿用原来的 Bundle ID 和 WebView 页面源。
如只需要重新打包已有快照，可在命令前加 `WORKBENCH_USE_EXISTING_SNAPSHOT=1`。

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `index.html` | 通用渲染器：菜单、视图、卡片、图表、实时刷新，以及会话 / 任务看板的本地状态与交互 |
| `config.js` | **唯一配置源**：菜单、视图、指标、卡片、文案都在这里 |
| `account-vault.js` | 账号管理界面及桌面消息接口 |
| `desktop/` | macOS WebView、钥匙串与 TOTP 实现 |
| `server/` | 可选 8090 `/chat` 模型代理端点（`chat_endpoint.py` + 补丁）和 `mcp_server.py`（把 8090 的查询与看板封装成 MCP 工具，供 Orca / Codex / Claude Code 调用，依赖装在 `server/.venv-mcp`） |
| `live.example.js` | 脱敏示例数据快照，clone 后复制成 `live.js` |
| `live.js` | `sync-live.py` 生成的本机真实数据（不提交） |
| `sync-live.py` | 汇总 8090 服务、签到日志、只读余额、WAL 活跃状态、模型用量 |
| `wb-balance.py` | 只读查询 WorkBuddy 实时积分余额（复用签到脚本鉴权，绝不签到 / 领奖） |
| `wb-usage.py` | 扫描本机会话记录，产出 `usage.json`（不提交） |
| `build.sh` | 同步数据 → 内联生成 `dist/` → 可选编译打包并安装 |
| `make-icon.py` / `workbench.icns` | 桌面图标，脚本可重新生成 |
| `dist/` | 构建产物（不提交） |

## 改配置

`config.js` 里 `window.WB_CONFIG` 是唯一配置源。支持的块类型：
`metrics` / `cards` / `agents` / `usage` / `usage-notes` / `workspace` / `board` / `automation` / `boardtrend` / `signin` / `launcher` / `antigravity` / `accounts` / `footnote`。

- 加视图：在 `navGroups` 加菜单项，在 `views` 加一段 `blocks`
- 加减指标 / 卡片 / 文案：直接改对应 block
- 改完浏览器刷新 `index.html` 立即生效；**要进入桌面壳必须 `./build.sh --app` 重新打包**

## 数据链路

本机端点（由 `codex-eink` 的 8090 服务提供，已开启 CORS 与 Private-Network 预检头）：

| 端点 | 数据 |
| --- | --- |
| `/json?page=0` | Codex 额度（wham/usage） |
| `/json?page=1` | Trae CN 积分与套餐用量 |
| `/workbuddy?live=1` | 签到日志明细 + 只读实时余额 |
| `/usage` | 跨 Agent 用量与模型分布（`?refresh=1` 强制重新采集） |
| `/signin?run=1` | 手动执行 `signin.py auto`；不带 `?run=1` 只返回说明，不执行 |
| `/launch` | 快捷启动状态：白名单内各 Agent 的安装路径、版本、运行中（服务端 `pgrep` 一次探测） |
| `/launch?open=<id>` | 按白名单 id 启动应用（服务端执行 `open -a` 或 `open -a Terminal`）；`?dry=1` 只返回命令不执行。仅回环可调，不接受任意命令 |
| `/antigravity` | 汉化补丁本机状态（客户端/补丁版本、免改包模式、进程与签名）；`?check=1` 查云端最新 Release，`&force=1` 跳过 5 分钟缓存，`?launch=1` 启动 `--launch-signed`。仅回环可调，不下载、不覆盖客户端 |
| `/board` | 任务看板持久化（`~/.workbuddy/board.json`）。GET 读全量；POST `{op:replace/add/update/remove}` 写，仅回环可调，CORS 仅此路径放行 POST |
| `POST /chat` | 可选的模型代理。桌面端通过回环地址和独立访问密钥调用，返回 `text/event-stream` |

## 多 Agent 协同（Orca + MCP）

整体架构：**Orca 做编排层**（多 Agent 调度、worktree 隔离），**`server/mcp_server.py` 做薄薄一层工具桥**，把 8090 服务的能力封装成 MCP 工具；工作台页面与 Agent 共享同一份数据。

- MCP server 用独立 venv 运行：`server/.venv-mcp/bin/python server/mcp_server.py`（首次：`/usr/local/bin/python3 -m venv server/.venv-mcp && server/.venv-mcp/bin/pip install "mcp<2"`）。
- 只读工具：`wb_codex_quota` / `wb_trae_usage` / `wb_workbuddy_status` / `wb_usage_stats` / `wb_board_list`；写工具：`wb_board_add` / `wb_board_update` / `wb_board_remove`（改 `~/.workbuddy/board.json`）。
- 注册进 Codex CLI：`codex mcp add workbuddy -- <repo>/server/.venv-mcp/bin/python <repo>/server/mcp_server.py`；只读工具已在 `~/.codex/config.toml` 配置 `approval_mode = "approve"`，**写工具保持默认每次询问**。
- 看板同步：`index.html` 保存任务后防抖全量 POST 到 8090 `/board`，每 20s 轮询拉取；服务端为空的首次启动会把本地任务迁移上去。Agent 通过 MCP 写看板，页面 20s 内自动出现；本地离线时回退 localStorage。
- 注意：Codex 会话启动时会缓存 MCP 工具列表，**新增工具后要新开一个会话**才能看到。


如需在线模型，按 `server/chat_endpoint.py` 顶部注释部署 `chat_endpoint.py` 和 `codex_eink_chat.patch`。参照 `server/chat.example.json` 配置 `~/.workbuddy/chat.json`，保留已有模型设置，新增独立的 `access_token`（可用 `openssl rand -hex 32` 生成），并用 `chmod 600 ~/.workbuddy/chat.json` 限制读取权限。重启 8090 后，可在 Workbench.app 选择「在线模型」。

旧版本已接入 `/chat` 的环境需要更新 `chat_endpoint.py`，并把 8090 通用 CORS 允许方法恢复为原来的 `GET, OPTIONS`。新的聊天实现不通过浏览器跨域调用。选择在线模型时，本次输入和勾选的上下文会发给配置的模型服务。若连接失败，工作台会提示并使用本机模板；已有部分回复时会保留它并提供重试。

`wb-usage.py` 的统计口径：

- 一次「模型请求」= WorkBuddy 一个 `conversationRequestId` / Codex 一个 `thread_turns` turn
- WorkBuddy 积分来自 `~/.workbuddy/workbuddy.db` 的 `session_usage.credit_json`（真实消耗）
- Codex 模型名来自 `~/.codex/sessions/**/*.jsonl.zst` 的 `turn_context.model`，token 来自逐 turn 的 `token_usage_record`
- 归档未覆盖的近期 turn 归入「未记录模型」，不猜测模型名；`threads.tokens_used` 是累计计数，不当作单次 token
- **Trae CN 会话明细存于加密数据库，无法按模型统计**，页面如实标注、不计入模型分布；其额度看上方 Trae 卡片
- 各平台积分口径不同，不跨平台相加

页面默认展示打包时的快照（离线可用），点仪表盘「刷新」并行请求四个端点；用量模块另有「重新采集」按钮强制重扫本机会话记录。刷新后任务看板顶部的「活跃 Agent」也会跟着 `WB_LIVE.agents` 同步。

**手动签到按钮**不是演示交互：前端 fetch 本机 8090 的 `/signin?run=1`，服务端用与 `workbuddy-auto-signin.plist` 相同的环境变量（`SSL_CERT_FILE`、`PYTHONIOENCODING`、工作目录）执行 `signin.py auto`，并把 stdout 的 JSON 行追加回 `/tmp/workbuddy-auto-signin.out`，再返回最新日志供页面更新指标。安全约束：仅 `127.0.0.1` / `::1` 可调用（其它地址 403）、`?run=1` 才执行、服务端带并发锁与 480s 超时；脚本自身幂等，今日已签返回 `ALREADY`。执行需要 8090 服务在线——纯静态 HTML 无法直接运行本地脚本。

**快捷启动页**同样不是静态展示：前端只传 Agent id 给 `/launch?open=<id>`，服务端用 `codex_eink.py` 里固定的 `LAUNCH_AGENTS` 白名单生成命令（`open -a <绝对路径>`；Codex CLI 走 `open -a Terminal /tmp/wb-launch-codex.command`），带并发锁、25s 超时与回环限制，未知 id 直接拒绝——页面无法传入任意命令。安装、版本与运行状态由服务端 `pgrep -fl .` 一次取回后用各入口的精确正则匹配，切到本页与每 60 秒自动刷新。

**Antigravity 汉化模块**已迁入快捷启动页：本机状态由服务端执行 `node localize.js --check-status` 读取（客户端版本、`app.asar` 是否被汉化、本地 `app.asar.ready` 补丁是否匹配），并探测 `--launch-signed` 进程与 3388 控制中心；「检查更新」调补丁自带的 `release-manager.js` 的 `checkLatestRelease()`（GitHub API 失败走网页重定向兜底，Python 侧还有一层解析兜底），只比对版本、不下载也不覆盖任何文件；「启动中文界面」等价于终端里的 `node localize.js --launch-signed`，服务端会拒绝重复启动，日志写 `/tmp/wb-antigravity-launch.log`。三个动作都仅回环可调，云端查询结果缓存 5 分钟，`?force=1` 可强制刷新。

## 隐私 / 不要提交

`.gitignore` 已排除：`live.js`、`usage.json`、`dist/`、`*.app`、备份目录、预览截图、`__pycache__`。
这些文件含本机真实余额、会话记录与路径，**不要手动 `git add -f`**。会话、任务、焦点等录入内容保存在浏览器 `localStorage`。在线模型只接收发送时选定的内容。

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
- 对话使用本机模板：默认如此。选择「在线模型」后仍回落时，检查 8090 的 `/chat` 与 `~/.workbuddy/chat.json` 中的模型和访问密钥
- 看板看起来还是旧的三列：确认正在运行新版本。新版本会自动迁移 `wb-workspace-v1`，现有编辑保存在 `wb-workspace-v2`
- 刷新失败：确认 8090 服务在运行且带 CORS 头；离线时自动显示打包快照
- 点「立即执行签到」提示无法连接：按钮依赖 8090 服务，用 `launchctl kickstart -k gui/501/com.jue.codex-eink` 重启后再试；端点仅本机回环可调
- 快捷启动卡片显示「启动失败」或状态不准：先点「刷新状态」；状态依赖服务端 `pgrep`，启动依赖 `open`，二者都在 8090 服务进程内执行。新增 Agent 入口要改 `codex_eink.py` 的 `LAUNCH_AGENTS` 并重启服务，改 `config.js` 不会增加白名单
- 「检查更新」报云端检查失败：GitHub API 常被限流，端点会自动走网页重定向兜底；仍失败时看 `/tmp/wb-antigravity-launch.log` 或稍后重试，页面会保留上一次成功的版本信息
- 打包后还是旧内容：`config.js` 改动必须 `./build.sh --app` 重新打包
- 找不到 zstd：`brew install zstd`；缺它只会让 Codex 归档模型名不可用，用量仍按 turn 统计
