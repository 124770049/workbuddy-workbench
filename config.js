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
 *   chat     本地会话工作台 { sessions, pills, messages, capabilities, note }
 *                 会话可切换 / 新建 / 重命名 / 删除；输入框可离线试发消息；
 *                 自己发的消息可一键「派工」到任务看板；全部存 localStorage
 *   board    本地任务看板 { cols:[{title,tickets}], add:true }
 *                 待派工 / 进行中 / 待验收三列，可新增、推进 / 退回、拖拽、删除；
 *                 列计数与顶部 metrics 联动，数据存 localStorage
 *   signin   手动签到   { title } —— 调本机 8090 的 /signin?run=1，等价执行
 *                 signin.py auto；幂等（已签返回 ALREADY），执行后刷新指标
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
 *   chat / board 的 sessions、messages、tickets 只是「首次打开时的初始种子」，
 *   之后以本机 localStorage（key: wb-workspace-v1）为准；改配置里的种子
 *   不会影响已有数据，可用看板下方「恢复初始」重置。
 * ------------------------------------------------------------
 */
window.WB_CONFIG = {
  brand: {
    title: 'WorkBuddy 工作台',
    subtitle: '本地 · 仅自己使用',
    footer: '本地工作区 · 数据不出本机'
  },

  /* 左侧菜单：分组 + 条目；id 必须与 views 里的 id 一一对应 */
  navGroups: [
    {
      label: '本机 · 真实数据',
      items: [
        { id: 'signin', label: '签到控制台', title: '签到自动化控制台',
          desc: '签到日志、定时任务与成长中心待办；可导入日志刷新，也可点「立即执行签到」手动补跑' },
        { id: 'metrics', label: 'AI 仪表盘', title: 'AI 仪表盘 · 多 Agent 额度与模型用量',
          desc: 'WorkBuddy / Codex / Trae 真实额度，以及跨所有模型的近 7/30 天用量与全量模型分布' }
      ]
    },
    {
      label: '本地工作区',
      items: [
        { id: 'harness', label: 'AI 工作台', title: 'AI 工作台 / Harness',
          desc: '可切换 / 新建会话，输入框离线试发消息，消息可一键派工到看板；右侧是插件与专家' },
        { id: 'board', label: 'Agent 任务看板', title: '人与 Agent 任务看板',
          desc: '待派工 / 进行中 / 待验收三列，可新增、推进、拖拽、删除任务' },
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
        { kind: 'footnote', text: '签到快照可用「导入日志」刷新，也可点「立即执行签到」手动补跑；AI 仪表盘读本机 8090 实时数据。其余页面是本地工作区，内容只存这台机器。' }
      ]
    },

    {
      id: 'harness',
      blocks: [
        { kind: 'footnote', text: '本地工作区 · 会话、消息与能力标记只保存在本机浏览器；输入框可离线试发，不调用任何模型；自己发的消息可一键派工到任务看板。' },
        { kind: 'chat',
          sessions: [
            { text: '整理本周签到日志' },
            { text: '工作台代码上传与打包' },
            { text: 'AI 仪表盘口径核对', sub: true },
            { text: '周报草稿', sub: true }
          ],
          pills: ['GitHub', '资料库', 'Agent Mail', '表格', '文档', 'codex-eink'],
          messages: [
            { who: '本机工作区', text: '本地工作区已就绪：左侧可切换或新建会话，下方输入框可离线试发消息（不会调用模型）。自己发的消息点「派工」即可送到任务看板。' }
          ],
          capabilities: [
            { name: 'GitHub',         kind: '连接器',   state: '已连接',   on: true },
            { name: '资料库',         kind: '连接器',   state: '可用',     on: true },
            { name: 'Agent Mail',     kind: '连接器',   state: '可用',     on: true },
            { name: 'codex-eink',     kind: '本机服务', state: ':8090',    on: true },
            { name: '金融分析',       kind: '专家',     state: '内置',     on: false },
            { name: '法律合规',       kind: '专家',     state: '内置',     on: false },
            { name: '内容写作',       kind: '专家',     state: '内置',     on: false },
            { name: '媒体工作助理',   kind: '专家',     state: '内置',     on: false }
          ],
          note: '点击切换本机标记，不改变连接器配置。'
        }
      ]
    },

    {
      id: 'board',
      blocks: [
        { kind: 'footnote', text: '本地工作区 · 待派工 / 进行中 / 待验收；新增、推进、拖拽与删除都保存在本机浏览器；「活跃 Agent」取 AI 仪表盘的真实接入数。' },
        { kind: 'metrics', cols: 4, items: [
          { id: 'b-todo',   label: '待派工',    value: '—' },
          { id: 'b-doing',  label: '进行中',    value: '—' },
          { id: 'b-review', label: '待验收',    value: '—' },
          { id: 'b-agents', label: '活跃 Agent', value: '—' }
        ]},
        { kind: 'board', add: true, cols: [
          { title: '待派工', tickets: [
            { text: '整理签到脚本的错误码表',        owner: '未定',      priority: '中', small: '来自：签到控制台' },
            { text: '梳理 GitHub 两个仓库近 30 天提交', owner: '未定',    priority: '低', small: '来自：GitHub 连接器' },
            { text: '写一份工作台选型结论',          owner: '我',        priority: '高', small: '来自：起始页待办' }
          ]},
          { title: '进行中', tickets: [
            { text: '修复深信服 CA 导致的证书校验失败', owner: 'Agent',   priority: '高', small: '已导出 ca-bundle.pem' },
            { text: '配置每周自动更新检查',             owner: 'Agent',   priority: '中', small: '每周一 09:00' }
          ]},
          { title: '待验收', tickets: [
            { text: 'launchd 定时任务上线',   owner: '我', priority: '高', small: '验收人：我 · 退出码 0' },
            { text: '首次成长中心领奖 +300', owner: '我', priority: '低', small: '验收人：我 · 已确认' }
          ]}
        ]}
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
            { t: 'AI 工作台与任务看板已可本地交互，数据不出本机', badge: 'ok' }
          ] }
        ]},
        { kind: 'cards', cols: 1, cards: [
          { title: '关于「复刻网上那个工作台」', lines: [
            '这一版把几种常见形态做成了可用的本地工作区：签到控制台与 AI 仪表盘读本机真实数据；AI 工作台、任务看板、个人起始页可离线交互，内容只存本机浏览器。',
            { t: '如果你指的是某个具体产品，把名字、链接或截图发我，我按它的布局、配色和交互单独做一版；也可以把某一版深化成最终形态。', cls: 'sub' },
            { t: 'AI 仪表盘的额度、用量与模型分布来自本机 8090 服务与会话记录；会话、任务、焦点由你在本机录入。', cls: 'sub' }
          ] }
        ]}
      ]
    }
  ]
};
