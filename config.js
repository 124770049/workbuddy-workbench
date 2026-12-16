/*
 * WorkBuddy 工作台 · 唯一配置文件
 * ------------------------------------------------------------
 * 改这个文件就能加减菜单、视图、指标、卡片、文案，不用碰 index.html。
 * 纯本地、不联网；index.html 会用 <script src="config.js"> 读它。
 *
 * 支持的块类型（block.kind）：
 *   metrics  指标卡组   { cols:2|3|4, items:[{id,label,value}] }
 *   cards    卡片组     { cols:1|2|3|4, cards:[card] }
 *   agents   多 Agent   { cols:3 } —— 由 live.js 的 window.WB_LIVE 驱动，
 *                         顶部真实汇总指标 + 每个 Agent 一张额度卡片
 *   usage    跨 Agent 用量/模型分布 { title } —— 由 window.WB_LIVE.usage 驱动，
 *                         近 7/30 天用量柱状图 + 全量历史模型分布 + 来源口径
 *   workspace 本地办公工作台 { modes, chips, sessions, messages, capabilities, note }
 *                 会话可切换 / 新建 / 重命名 / 删除；回答优先调用 8090 的 /chat，
 *                 不可用时回落到本机模板；待办提议可一键加入看板
 *   board    本地任务看板 { cols:[{title,tickets}], add:true }
 *                 待办 / 进行中 / 待验收 / 已完成四列，可拖拽、筛选、详情抽屉；
 *                 支持自然语言新增（日期 / 时间 / 优先级 / 负责人 / 标签）
 *   automation 自动化与复盘 { rules:[{name,action,trigger,expr,enabled,desc,next}] }
 *                 定时与事件规则、运行日志、近 7 天完成趋势
 *   signin   手动签到   { title } —— 调本机 8090 的 /signin?run=1，等价执行
 *                 signin.py auto；幂等（已签返回 ALREADY），执行后刷新指标
 *   launcher  快捷启动 { title } —— 调本机 8090 的 /launch：
 *                 只读列出白名单内的本机 Agent（安装、版本、运行中），
 *                 点「启动」走 ?open=<id>；命令由服务端固定，页面只传 id
 *   antigravity 汉化状态 { title } —— 调本机 8090 的 /antigravity：
 *                 状态读取 / 检查更新 (?check=1&force=1) / 启动中文界面 (?launch=1)；
 *                 已迁入「快捷启动」视图，不再单独占一个菜单项
 *   accounts 桌面账号管理
 *   usage-notes 用量来源与统计口径
 *   footnote 页脚说明   { text }
 *
 * 数据文件：
 *   config.js  静态配置（本文件，改完浏览器直接刷新即可看到）
 *   live.js    由 sync-live.py 生成的本机实时数据快照；build.sh 会把它
 *              连同本文件一起内联进 dist/index.html，供 Pake 打包。
 *
 * card 支持：title, tag, lines[], kv[], tasks[], bars[], pills[],
 *           links[], note, custom('log'|'focus')
 *   line : 字符串 或 {t, cls:'sub|mono', badge:true|'ok'|'warn', tag:true}
 *   kv   : {k, v, badge:'ok'|'warn', mono:true, tag:true}
 *   task : {key, text}   （key 用于 localStorage 记住勾选）
 *   bar  : {label, h}    （h 为百分比数值）
 *   link : {text, url}
 *
 * 本地工作区说明：
 *   workspace / board / automation 的 sessions、messages、tickets、rules 只是
 *   「首次打开时的初始种子」，之后以本机 localStorage（key: wb-workspace-v2）为准；
 *   旧的 wb-workspace-v1 会在首次运行时自动迁移。
 * ------------------------------------------------------------
 */
window.WB_CONFIG = {
  brand: {
    title: 'WorkBuddy 工作台',
    subtitle: '本地 · 仅自己使用',
    footer: '本地工作区 · 默认本机处理'
  },

  /* 左侧菜单：分组 + 条目；id 必须与 views 里的 id 一一对应 */
  navGroups: [
    {
      label: '本机 · 真实数据',
      items: [
        { id: 'signin', label: '签到控制台', title: '签到自动化控制台',
          desc: '签到日志、定时任务与成长中心待办；可导入日志刷新，也可点「立即执行签到」手动补跑' },
        { id: 'metrics', label: 'AI 仪表盘', title: 'AI 仪表盘 · 多 Agent 额度与模型用量',
          desc: 'WorkBuddy / Codex / Trae 真实额度，以及跨所有模型的近 7/30 天用量与全量模型分布' },
        { id: 'launcher', label: '快捷启动', title: '快捷启动 · 本机 Agent 入口',
          desc: '一键打开 WorkBuddy / Codex / Trae / 豆包 / Antigravity；含汉化补丁状态、检查更新与中文界面启动' }
      ]
    },
    {
      label: '本地工作区',
      items: [
        { id: 'harness', label: 'AI 工作台', title: 'AI 办公工作台',
          desc: '会话、上下文、工具调用与产物一体；生成的待办可一键加入看板' },
        { id: 'board', label: 'Agent 任务看板', title: '自动化任务看板',
          desc: '待办 / 进行中 / 待验收 / 已完成四列，支持详情抽屉、筛选与自然语言新增' },
        { id: 'start', label: '个人起始页', title: '个人起始页',
          desc: '焦点、待办、日程与快捷入口；焦点与勾选状态保存在本机' }
      ]
    },
    {
      label: '其他',
      items: [
        { id: 'accounts', label: '账号管理', title: '账号管理',
          desc: '管理登录账号、密码和两步验证码' },
        { id: 'about', label: '关于与复刻', title: '关于与复刻',
          desc: '桌面端形态、真实数据来源、本地交互与隐私说明' }
      ]
    }
  ],

  /* 签到页的初始快照，导入日志后会被覆盖；「恢复快照」用它还原 */
  snapshot: {
    line: 'ALREADY · 今日已签过 +100 · GROWTH +300 · needs_attention false',
    note: '已恢复 09:45 的真实快照。',
    fields: { today: '+100', balance: '849.18', growth: '+300', streak: '0 天' },
    fieldIds: { today: 'm-today', balance: 'm-balance', growth: 'm-growth', streak: 'm-streak' },
    focusDefault: '把自动签到跑稳，挑一个工作台形态'
  },

  /* 每个视图 = 一组 block；加一个新视图只要在这里加一段 + 上面加一个菜单项 */
  views: [
    {
      id: 'signin',
      blocks: [
        { kind: 'metrics', cols: 4, items: [
          { id: 'm-today',   label: '今日积分',     value: '+100' },
          { id: 'm-balance', label: '积分余额',     value: '849.18' },
          { id: 'm-growth',  label: '成长中心本次', value: '+300' },
          { id: 'm-streak',  label: '连续签到',     value: '0 天' }
        ]},
        { kind: 'cards', cols: 2, cards: [
          { title: '定时任务', lines: [
            '每天 00:05 · 每 4 小时 · 每次登录',
            { t: '上次退出码 0 · 日志最后一行 ALREADY', cls: 'sub' },
            { t: '下次更新检查 12-14 09:00', badge: true },
            { t: '~/Library/LaunchAgents/workbuddy-auto-signin.plist', cls: 'mono sub' }
          ]},
          { title: '系统状态', kv: [
            { k: '证书修复（Sangfor CA）', v: '已启用',   badge: 'ok' },
            { k: '脚本版本',              v: '9eef613', mono: true },
            { k: 'GitHub 连接器',         v: '已连接',   badge: 'ok' },
            { k: '每周更新检查',          v: 'ACTIVE',   badge: 'ok' }
          ]}
        ]},
        { kind: 'cards', cols: 2, cards: [
          { title: '成长中心待办', tag: '需手动完成', tasks: [
            { key: 't1', text: '体验「媒体工作助理」专家 +50' },
            { key: 't2', text: '体验「采访素材整理」技能 +50' },
            { key: 't3', text: '下载桌面端体验「内容发布排期」灵感 +100' }
          ], note: '勾选状态只存在本机浏览器，不上传。' },
          { title: '最近一次执行', custom: 'log',
            note: '选择 /tmp/workbuddy-auto-signin.out 可导入真实日志，自动读最后一行 JSON 更新上方指标。' }
        ]},
        { kind: 'signin', title: '手动执行签到脚本' },
        { kind: 'footnote', text: '签到快照可用「导入日志」刷新，也可点「立即执行签到」手动补跑；AI 仪表盘读本机 8090 实时数据。' }
      ]
    },

    {
      id: 'launcher',
      blocks: [
        { kind: 'metrics', cols: 4, items: [
          { id: 'lc-installed', label: '已装入口', value: '—' },
          { id: 'lc-running',   label: '运行中',   value: '—' },
          { id: 'agy-latest',   label: '云端最新', value: '—' },
          { id: 'agy-mode',     label: '汉化模式', value: '—' }
        ]},
        { kind: 'launcher', title: '快捷启动 · Agent 入口' },
        { kind: 'antigravity', title: 'Antigravity 汉化 · 检查更新与启动' },
        { kind: 'cards', cols: 2, cards: [
          { title: '启动与汉化口径', lines: [
            '启动命令由 8090 服务端白名单固定，页面只传 Agent id，不接受任意命令。',
            { t: '汉化项目：antigravity-cn-community/Antigravity-Chinese-Localization', cls: 'sub' },
            { t: '本机目录：~/.gemini/antigravity/scratch/Antigravity-Chinese-Localization', cls: 'mono sub' },
            { t: '中文界面：node localize.js --launch-signed（需保持启动窗口打开）', cls: 'sub' },
            { t: '控制中心：node localize.js（127.0.0.1:3388），可下载/还原汉化包', cls: 'sub' }
          ]},
          { title: '安全与更新口径', kv: [
            { k: '官方 app.asar',      v: '只读不改',   badge: 'ok' },
            { k: 'Google 代码签名',    v: '保留',       badge: 'ok' },
            { k: '云端检查',           v: '仅读 Release', mono: true },
            { k: '仅本机回环可调',     v: '127.0.0.1',  mono: true }
          ], note: '检查更新只查询 GitHub 最新 Release 并比对版本号，不下载、不覆盖、不重启客户端。' }
        ]},
        { kind: 'footnote', text: '状态来自本机 8090 的 /launch 与 /antigravity：安装与进程由服务端 pgrep 探测，云端版本复用补丁自带的 release-manager.js（API 失败走网页重定向兜底）。' }
      ]
    },

    {
      id: 'harness',
      blocks: [
        { kind: 'footnote', text: '默认使用本机模板。选择在线模型时，本次输入以及勾选的上下文会发给配置的模型服务。' },
        { kind: 'workspace',
          modes: [
            { id: 'auto',    label: '自动' },
            { id: 'ask',     label: '问答' },
            { id: 'extract', label: '提取待办' },
            { id: 'doc',     label: '生成文档' },
            { id: 'weekly',  label: '周报' },
            { id: 'plan',    label: '今日计划' }
          ],
          chips: [
            { mode: 'plan',    label: '生成今日计划', prompt: '按优先级整理今天的看板任务。' },
            { mode: 'extract', label: '提取待办',     prompt: '12-11 办公自动化评审纪要：请补充看板的筛选与搜索，尽快确认 /chat 接口字段；麻烦整理一份规则触发条件清单，周五前给出。' },
            { mode: 'doc',     label: '总结文档',     prompt: '把《办公自动化方案 v1》总结成 5 条要点，并给出下一步建议。' },
            { mode: 'weekly',  label: '写周报',       prompt: '生成本周周报，重点写办公自动化和任务看板。' }
          ],
          sessions: [
            { text: '今日计划' },
            { text: '周报草稿' },
            { text: '签到异常排查' },
            { text: '办公自动化设计' }
          ],
          messages: [
            { role: 'user', text: '帮我看下今天要做什么，按优先级排一下。' },
            { role: 'ai', blocks: [
              { type: 'tool', name: '读取今日任务与日程', status: 'ok',
                rows: [['未完成任务', '8 项'], ['今日到期', '4 项'], ['逾期任务', '1 项']] },
              { type: 'text', text: '今天有 8 项待办，其中 4 项今天到期、1 项已逾期，另有 2 场会议。建议先处理逾期项，10:30 前完成 P0 评审，下午集中做需要连续时间的周报。下面是建议顺序：' },
              { type: 'proposal', title: '建议加入今天的前三项', items: [
                { title: '修复深信服 CA 证书续期', owner: '我', priority: 'P1', dueIn: 0, at: '09:30', tag: '逾期' },
                { title: '评审办公自动化看板设计稿', owner: '我', priority: 'P0', dueIn: 0, at: '10:30', tag: '会议' },
                { title: '生成周报草稿', owner: 'Agent', priority: 'P2', dueIn: 0, at: '17:00', tag: '文档' }
              ]},
              { type: 'text', text: '点「加入」即可进入待办列，截止时间与来源会话会自动带上。' }
            ]}
          ],
          capabilities: [
            { name: '本机 8090 服务', state: ':8090', on: true },
            { name: '飞书',           state: '未接入', on: false },
            { name: '文档目录',       state: '本机',   on: true },
            { name: 'GitHub',         state: '已连接', on: true }
          ],
          note: '连接器状态只做展示；飞书接入前，「消息提取」用手动粘贴纪要。'
        },
        { kind: 'automation', rules: [
          { id: 'r1', name: '每日 09:00 生成今日计划', action: 'daily-plan', trigger: 'cron', expr: '0 9 * * *', enabled: true,
            desc: '按未完成任务的优先级生成今日计划', next: '明天 09:00' },
          { id: 'r2', name: '任务到期前 1 天提醒', action: 'due-remind', trigger: 'cron', expr: '0 18 * * *', enabled: true,
            desc: '每天 18:00 检查明天到期的任务，并写入运行日志', next: '今天 18:00' },
          { id: 'r3', name: '飞书消息提取待办', action: 'extract-messages', trigger: 'event', expr: 'message.received', enabled: true,
            desc: '识别「请 / 麻烦 / 需要」句式；飞书未接入时跳过本次', next: '实时' },
          { id: 'r4', name: '每周五 18:00 生成周报', action: 'weekly-report', trigger: 'cron', expr: '0 18 * * 5', enabled: true,
            desc: '汇总本周完成和当前进行中、逾期的任务', next: '周五 18:00' },
          { id: 'r5', name: '逾期任务自动升级', action: 'escalate', trigger: 'cron', expr: '0 10 * * *', enabled: false,
            desc: '逾期任务 P2→P1、P1→P0，并写入运行日志', next: '每天 10:00' }
        ]}
      ]
    },

    {
      id: 'board',
      blocks: [
        { kind: 'footnote', text: '本地工作区 · 四列流转、详情抽屉、筛选与自然语言新增都保存在本机浏览器；逾期与今日到期按本机日期计算。' },
        { kind: 'board', add: true, cols: [
          { title: '待办', tickets: [
            { text: '修复深信服 CA 证书续期', desc: '签到脚本依赖 ca-bundle.pem，证书过期会导致校验失败。', owner: '我', priority: 'P1', dueIn: -1, at: '18:00', tags: ['安全', '运维'], source: '自动化',
              subtasks: [{ t: '导出新的 ca-bundle.pem', done: true }, { t: '替换 signin 脚本证书', done: false }] },
            { text: '把会议纪要提取成任务并派工', desc: '从 12-11 评审纪要中识别 3 条待办，确认后进入看板。', owner: 'Agent', priority: 'P1', dueIn: 0, at: '11:30', tags: ['AI', '会议'], source: '对话',
              subtasks: [{ t: '读取纪要', done: true }, { t: '识别待办', done: true }, { t: '等待确认入板', done: false }] },
            { text: '生成 12 月第二周周报草稿', desc: '汇总本周完成、逾期与自动化运行情况。', owner: 'Agent', priority: 'P2', dueIn: 0, at: '18:00', tags: ['汇报'], source: '自动化' }
          ]},
          { title: '进行中', tickets: [
            { text: '评审办公自动化看板设计稿', desc: '确认四列结构、详情抽屉与自动化规则范围。', owner: '我', priority: 'P0', dueIn: 0, at: '15:00', tags: ['产品'], source: '手动',
              subtasks: [{ t: '看板四列与字段', done: true }, { t: '对话产物入板流程', done: true }, { t: '规则范围确认', done: false }] },
            { text: '整理规则触发条件清单', desc: '覆盖定时、事件、治理三类规则，标注执行位置与失败策略。', owner: '我', priority: 'P2', dueIn: 2, at: '17:00', tags: ['自动化'], source: '对话' },
            { text: '补跑 12-08 失败的签到记录', desc: '证书修复后手动补跑一次，确认返回 ALREADY。', owner: 'Agent', priority: 'P1', dueIn: 0, at: '20:00', tags: ['运维', '签到'], source: '自动化',
              subtasks: [{ t: '修复证书', done: true }, { t: '手动补跑', done: false }] }
          ]},
          { title: '待验收', tickets: [
            { text: '确认 /chat 接口字段与流式协议', desc: '对齐 delta / tool / proposal / doc 四类事件。', owner: '我', priority: 'P1', dueIn: 1, at: '12:00', tags: ['接口'], source: '对话' },
            { text: '确认看板「待验收」的验收标准', desc: '谁验收、验收通过后是否自动归档。', owner: '我', priority: 'P2', dueIn: 1, at: '18:00', tags: ['产品'], source: '手动' }
          ]},
          { title: '已完成', tickets: [
            { text: '清理 dist 备份目录', desc: '保留最近两份，其余归档。', owner: 'Agent', priority: 'P3', dueIn: -2, at: '16:00', tags: ['清理'], source: '手动', doneIn: -2 },
            { text: '回复飞书：周五评审时间', desc: '确认 15:00–16:00，并同步会议室。', owner: '我', priority: 'P2', dueIn: -1, at: '10:00', tags: ['沟通'], source: '飞书', doneIn: -1 }
          ]}
        ]},
        { kind: 'boardtrend' }
      ]
    },

    {
      id: 'metrics',
      blocks: [
        { kind: 'agents', cols: 3 },
        /* 近 7 天用量 + 模型分布：真实数据，统计所有来源的模型（不只 WorkBuddy）。
           7/30 天切换、重新采集、来源与口径说明都在 index.html 的 usage 渲染器里。 */
        { kind: 'usage', title: '跨 Agent 模型用量' },
      ]
    },

    {
      id: 'start',
      blocks: [
        { kind: 'footnote', text: '本地起始页 · 焦点与勾选状态保存在本机浏览器；日程为本机定时任务时间。' },
        { kind: 'cards', cols: 1, cards: [
          { title: '今日焦点', custom: 'focus' }
        ]},
        { kind: 'cards', cols: 2, cards: [
          { title: '待办', tasks: [
            { key: 's1', text: '确认工作台最终形态' },
            { key: 's2', text: '看一眼下次自动更新检查的汇报' },
            { key: 's3', text: '手动完成 3 个成长中心任务' }
          ]},
          { title: '日程', lines: [
            '09:00 · 每周更新检查（每周一）',
            '00:05 / 每 4 小时 · 自动签到',
            { t: '12-14 09:00 · 下一次版本检查', cls: 'sub' },
            { t: '/tmp/workbuddy-auto-signin.out', cls: 'mono sub' }
          ], links: [
            { text: '签到脚本仓库',  url: 'https://github.com/88lin/workbuddy-auto-signin' },
            { text: 'WorkBuddy 官网', url: 'https://www.workbuddy.cn' }
          ] }
        ]}
      ]
    },

    {
      id: 'accounts',
      blocks: [{ kind: 'accounts' }]
    },

    {
      id: 'about',
      blocks: [
        { kind: 'footnote', text: '真实数据 · 三个 Agent 的额度与运行状态，加上跨所有模型的近 7 天用量与模型分布；由 build.sh 打包时从本机会话记录汇总。' },
        { kind: 'usage-notes' },
        { kind: 'cards', cols: 2, cards: [
          { title: '数据来源', lines: [
            { t: 'codex-eink 本机服务 · 127.0.0.1:8090', cls: 'mono' },
            'page=0 → Codex：chatgpt.com/backend-api/wham/usage',
            'page=1 → Trae：api.trae.cn/.../ide_user_ent_usage',
            '/workbuddy?live=1 → WorkBuddy：签到日志 + 只读余额接口',
            '/usage → 跨所有模型：wb-usage.py 扫描本机会话记录（近 7/30 天用量 + 全量模型分布）',
            { t: '余额走只读接口 billing/meter/get-user-resource-summary，由 wb-balance.py 复用签到脚本鉴权；不签到、不领奖', cls: 'sub' },
            { t: 'Agent 运行状态借鉴 codex-eink 的 WAL 活跃检测，简化为最近 180 秒 mtime 判定', cls: 'sub' },
            { t: '口径提醒：Trae 的 total_balance 是剩余积分，usage_summary 是套餐用量，两者不是同一口径', cls: 'sub' }
          ], links: [
            { text: '打开 codex-eink 状态页', url: 'http://127.0.0.1:8090/' }
          ] },
          { title: '实时刷新', lines: [
            '默认展示打包时的快照，离线也能看；快照里的 WorkBuddy 余额已是打包那一刻的实时值。',
            '点仪表盘「刷新」会并行请求 8090 的四个端点，一次更新三个 Agent、实时余额、用量与模型分布。',
            { t: '服务端已开启 CORS（含 Chromium 私有网络预检头），刷新会真·实时查询余额；查询失败自动回落到签到日志。', cls: 'sub' },
            { t: '签到明细仍来自日志（每 4 小时 / 每次登录刷新），日志时间与余额时间分别标注在卡片上。', cls: 'sub' },
            { t: '用量模块支持「近 7 天 / 近 30 天」切换；点「重新采集」会强制重扫本机会话记录（/usage?refresh=1）。', cls: 'sub' }
          ] }
        ]},
        { kind: 'footnote', text: '要更新数据：改完配置跑 ./build.sh 看浏览器效果，再跑 ./build.sh --app 重新打包；脚本会自动重跑 sync-live.py 并把最新数据编进 app。' },
        { kind: 'cards', cols: 2, cards: [
          { title: '当前是什么', kv: [
            { k: '形态',     v: '本地单文件网页 + macOS 桌面壳' },
            { k: '页面结构', v: 'config.js 配置驱动' },
            { k: '网络',     v: '不需要，离线可用', badge: 'ok' },
            { k: '账号 / 登录', v: '无，仅自己使用' },
            { k: '工作区数据', v: '本机 localStorage' },
            { k: '真实数据', v: '签到日志 + 8090 + 会话记录', badge: 'ok' }
          ], note: '双击 Workbench.app 即可打开无地址栏窗口；也可用浏览器直接打开 index.html。' },
          { title: '桌面壳与下一步', lines: [
            '当前 .app 使用 macOS 的系统 WebView，无地址栏、离线可用。',
            { t: '账号管理通过桌面端访问系统钥匙串，凭证由本机保管。', cls: 'sub' },
            { t: '改完 config.js 后需重新打包，改动才会进入 .app。', cls: 'sub' },
            { t: 'AI 工作台默认在本机处理。选择在线模型时，所选内容会发给配置的模型服务。', cls: 'sub' }
          ] }
        ]},
        { kind: 'cards', cols: 1, cards: [
          { title: '关于「复刻网上那个工作台」', lines: [
            '签到控制台与 AI 仪表盘读取本机数据；任务看板和自动化规则保存在本机，AI 工作台可按需使用在线模型。',
            { t: '如果你指的是某个具体产品，把名字、链接或截图发我，我按它的布局、配色和交互单独做一版；也可以把某一版深化成最终形态。', cls: 'sub' },
            { t: 'AI 仪表盘的额度、用量与模型分布来自本机 8090 服务与会话记录；会话、任务、焦点由你在本机录入。', cls: 'sub' }
          ] }
        ]}
      ]
    }
  ]
};
