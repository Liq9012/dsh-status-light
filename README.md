# dsh-status-light

一个**Windows 桌面常驻的红绿灯**，实时显示 DeepSeek Harness 里 agent 的运行状态。
灯效不依赖浏览器窗口是否存在，也不会被 Word / Edge 盖住。

An **always-on-top traffic light for the Windows desktop** that mirrors the current
DSH agent run state. It keeps floating above other windows and keeps working while
the DSH window is in the background.

![五种状态](docs/preview-states.png)

---

## 五种状态

| 灯效 | 状态 | 含义 |
|---|---|---|
| 三灯呼吸 | `idle` | 空闲，没有任务在跑 |
| 绿黄红跑马灯 | `running` | 有 agent 正在执行 |
| 绿灯闪烁 | `done` | 任务完成 |
| 黄灯闪烁 | `waiting` | 等待你确认（审批 / 提问） |
| 红灯闪烁 | `error` | 报错或任务中断 |

优先级从高到低：**红 → 黄 → 跑马灯 → 绿 → 呼吸**。

## 交互

| 操作 | 结果 |
|---|---|
| **左键拖拽** | 移动悬浮窗 |
| **左键双击** | 打开 DSH 主界面，并跳到当前灯色对应的会话 |
| **右键** | 弹出菜单：`关闭悬浮窗` / `置顶` 或 `取消置顶`（只显示当前可用的那一项） |

双击会跳到哪个会话：

- 三灯呼吸（空闲）→ 只打开主界面，不切会话
- 跑马灯（执行中）→ **列表中靠上**的那个运行中会话
- 绿灯（完成）→ **最近完成**的会话
- 黄灯（等待确认）→ **最近需要确认**的会话
- 红灯（报错）→ **最近终止**的会话

打开红灯或绿灯对应的会话，等同于「已查看」，对应灯色会自动熄灭。

## 设置页

左侧栏 → **运行状态灯**。所有选项**即时生效，没有保存按钮**：

- 尺寸（小 / 中 / 大）、亮度（低 / 中 / 高）、光晕（关 / 弱 / 强）、不透明度（10%–100%）
- 跑马灯间隔、闪烁间隔、呼吸周期
- 「完成」保持时长、「报错」保持时长
- 灯效说明区：点击任一灯效即可在桌面窗口上临时模拟，`恢复自动` 回到真实状态

---

## 环境要求

- **Windows**（桌面窗口是 PowerShell + WinForms 实现的，其他平台不会启动窗口）
- **DeepSeek Harness**，并且使用带 Web 界面的 profile（`dsh web` / 桌面版）
- 无需 Node 依赖，无构建步骤

## 安装

本插件是一个 **DSH bundle**（`package.json` 的 `dsh.bundle.patch` 指向 `cordis.patch.yml`）。

1. 取得代码目录，例如 `D:\plugins\dsh-status-light`。
2. 在 profile 的 `package.json`（如 `~/.dsh/profiles/desktop/package.json`）里登记 bundle 与依赖：

```json
{
  "dsh": { "profile": { "bundles": ["@local/dsh-status-light"] } },
  "dependencies": { "@local/dsh-status-light": "link:D:/plugins/dsh-status-light" }
}
```

3. 重新打开 DSH（或在插件管理里启用）；左侧栏出现「运行状态灯」即为安装成功。

也可以把它当作普通插件安装：放进 profile 的 `node_modules`，再在该 profile 的 `cordis.patch.yml` 里插入一行。
两种方式等价，任选其一。

```yaml
# <profile>/cordis.patch.yml
- insert:
    - id: dsh-status-light
      name: '@local/dsh-status-light'
```

本机开发时可以直接做成 junction/symlink，改代码即时生效：

```powershell
New-Item -ItemType Junction `
  -Path "$env:USERPROFILE\.dsh\profiles\desktop\node_modules\@local\dsh-status-light" `
  -Target "D:\plugins\dsh-status-light"
```

## 用你自己的包名发布

仓库里默认用 `@local/dsh-status-light`。如果你想换成自己的名字，需要**同时**改三处，
再重新安装一次插件（不要手改 profile 的 package.json）：

1. `package.json` → `name`
2. `cordis.patch.yml` → `name`
3. `client.js` 第 2 行 → `id: '<新包名>'`（必须与 `package.json` 的 `name` 一致）

## 设置文件

```
~/.dsh/status-light/settings.json
```

| 字段 | 默认 | 说明 |
|---|---|---|
| `size` | `medium` | `small` / `medium` / `large` |
| `brightness` | `medium` | `low` / `medium` / `high` |
| `glow` | `high` | `off` / `low` / `high` |
| `opacity` | `1` | 0–1，红绿灯主体的全局不透明度 |
| `position` | `bottom-right` | `top-left` / `top-right` / `bottom-left` / `bottom-right` |
| `chaseMs` | `400` | 跑马灯一轮的时长 |
| `blinkMs` | `500` | 闪烁半周期 |
| `breathMs` | `3000` | 呼吸一整轮的时长 |
| `doneHoldMs` | `-1` | `-1`=保持到窗口重新聚焦，`0`=立即结束，或毫秒数 |
| `errorHoldMs` | `0` | `0`=保持到下次任务/手动清除，或毫秒数 |
| `previewTimeoutMs` | `8000` | 灯效模拟的自动结束时间 |

## 架构

```
index.js     Host 半边：状态机 + HTTP 接口 + 桌面窗口进程管理
client.js    Client 半边：设置页、侧栏入口、把页面状态回报给 Host
window.ps1   桌面悬浮窗：PowerShell + WinForms + 分层窗口（UpdateLayeredWindow）
```

- Host 在 `/api/dsh-status-light/state` 上同时提供 `GET`（快照）和 `POST`（动作），
  只接受本机同源请求 + `x-dsh-status-light-request: 1` 头。
- 桌面窗口是一个独立进程，每 600ms 拉一次快照；**它自己的 UI 线程从不做网络 I/O**
  （轮询和上报都跑在独立 runspace 上），所以灯效不会被卡住。
- 状态来源有两条通道：Host 侧的 `api-session/status` 等事件，以及 Web 页面回报的
  `running` / `pending` 快照。两者取并集，避免「插件加载前就在跑的任务」丢失。
- 双击是**跨进程**的：窗口只负责发现双击并把「当前灯色」告诉 Host，Host 解析出要打开
  的会话并写进 `openRequest`，最后由页面调用客户端导航 API 完成跳转。

## 排错

**点了「关闭悬浮窗」窗口不见了**
这是进程内隐藏，不会退出进程。恢复方式二选一：刷新页面（F5），或在插件管理里把
`dsh-status-light` 关闭再打开。后者会重启窗口进程，状态干净。

**窗口没出现 / 一直显示旧的灯色**
窗口进程被杀掉后由 Host 在 4 秒内重启。若 Web 端口变更，重启时会重新读取 origin。
手动清理残留进程：

```powershell
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
  Where-Object { $_.CommandLine -like '*window.ps1*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
```

**想看状态机最近的跳转记录**
接口快照加了 `?trace=1` 会附带最近 40 条状态迁移（默认不返回，避免每次轮询都传）：

```bash
curl "http://127.0.0.1:<port>/api/dsh-status-light/state?trace=1"
```

**窗口进程日志**

```
%TEMP%\dsh-status-light-window.log
```

## 兼容性

- **DSH 0.3.x**（在 0.3.0-rc.1 上验证）。插件已适配 0.3 的接口变化：
  - 读取问题卡片改用 `sessionProjections.getProjections()`，旧版 `stateOf()` 仍兼容
  - Web 路由显式声明 `auth: 'anonymous'`（新版默认 `required` 会 401），并保留 loopback + 同源 + 自定义请求头校验
  - 不再依赖 0.3 已删除的 Client 服务 `uiSession`
- Windows 10 / 11，Windows PowerShell 5.1（系统自带，无需安装 PowerShell 7）
- 只支持 Windows；在其他平台上插件会正常加载、设置页可用，但不会创建桌面窗口

## 更新日志

见 [CHANGELOG.md](CHANGELOG.md)。

## 贡献

欢迎提 Issue / Pull Request。提交前请确认：

- `node --check index.js && node --check client.js` 通过
- `window.ps1` 保留 UTF-8 BOM 且语法 0 错误（Windows PowerShell 5.1 读取无 BOM 文件会按 ANSI 处理，中文会坏）

## License

[MIT](LICENSE)
