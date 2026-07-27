# earss_source_zsxq

[Earss](https://github.com/ll1zt/earss) **source adapter** for **知识星球 (zsxq.com)** 星球群组内容：

| Route | Meaning |
|-------|---------|
| `earss://zsxq/group/<group_id>` | 星球最新（`scope=all`） |
| `earss://zsxq/group/<group_id>/<scope>` | 指定栏目 |

`scope`：

| all | digests | by_owner | questions | tasks |
| --- | ------- | -------- | --------- | ----- |
| 最新 | 精华 | 只看星主 | 问答 | 作业 |

`group_id` 从网页 URL 取得（如 `https://wx.zsxq.com/dweb2/index/group/88855458825252` → `88855458825252`）。  
`scope=all` 的规范 URL **不带** `/all` 段；带 `/all` 的输入会在 `resolve` 时归一化。

设计对齐 Earss [`docs/sources.md`](https://github.com/ll1zt/earss/blob/main/docs/sources.md)（**R1** `earss://` · **C2** `earss_source`），实现参考 RSSHub `lib/routes/zsxq/{group,utils,types}.ts`。

> v1 **只做星球（group）**。用户足迹 `user` 路由未实现。

## Auth（必读）

API 需要 Cookie 中的 **`zsxq_access_token`**。插件从**进程环境变量**读取，**不会**写入数据库 / `adapter_config` / git。

Cookie / token 解析顺序：

1. **静态** `EARSS_ZSXQ_COOKIE`（完整 Cookie 头，若设置则优先）
2. 否则静态 **`EARSS_ZSXQ_ACCESS_TOKEN`** / `ZSXQ_ACCESS_TOKEN` → `zsxq_access_token=<token>;`
3. 否则 **CookieCloud**（[ll1zt/cookie_cloud_server](https://github.com/ll1zt/cookie_cloud_server) 管理端导出）

### 静态 Token / Cookie

| 变量 | 说明 |
|------|------|
| **`EARSS_ZSXQ_ACCESS_TOKEN`** | 浏览器 Cookie 名 `zsxq_access_token` 的值 |
| `ZSXQ_ACCESS_TOKEN` | 兼容 RSSHub；`EARSS_ZSXQ_*` 未设时回退 |
| `EARSS_ZSXQ_COOKIE` | 完整 Cookie 头；设置后优先于单独 token |

获取 token：

1. 登录知识星球网页版：<https://wx.zsxq.com>
2. 开发者工具 → Application → Cookies → `https://wx.zsxq.com`
3. 复制 **`zsxq_access_token`** 的值

### CookieCloud（推荐）

对齐服务端 admin 导出。默认使用 **`format=raw`**（JSON cookie 数组，与 zsxq 域常见导出一致），也支持 **`format=header`**。

```bash
# raw（默认）— 与 cookie_cloud_server 导出一致
curl -sS -H "Authorization: Bearer $PASSWORD" \
  "http://127.0.0.1:4000/get/$UUID?format=raw&domain=zsxq.com"

# header（可选）
curl -sS -H "Authorization: Bearer $PASSWORD" \
  "http://127.0.0.1:4000/get/$UUID?format=header&domain=zsxq.com"
```

| 变量 | 说明 |
|------|------|
| **`EARSS_ZSXQ_COOKIE_CLOUD_URL`** | 服务根 URL，如 `http://127.0.0.1:4000`（不要带 `/get/...`） |
| **`EARSS_ZSXQ_COOKIE_CLOUD_UUID`** | 同步 uuid |
| **`EARSS_ZSXQ_COOKIE_CLOUD_TOKEN`** | Bearer，同 `COOKIE_CLOUD_SERVER_PASSWORD` |
| `EARSS_ZSXQ_COOKIE_CLOUD_DOMAIN` | 默认 `zsxq.com` |
| `EARSS_ZSXQ_COOKIE_CLOUD_FORMAT` | 默认 `raw`；可设 `header` |
| `EARSS_ZSXQ_COOKIE_CLOUD_CACHE_MS` | 进程内缓存 TTL，默认 `300000`（5 分钟） |

行为：

- 请求 `GET {URL}/get/{UUID}?format={raw\|header}&domain={domain}`，`Authorization: Bearer {TOKEN}`
- **`raw`**：JSON 数组 `[{ "name", "value", ... }, ...]` → 拼成 `name=value; ...`，且必须含 **`zsxq_access_token`**
- **`header`**：正文按 `name=value; ...` Cookie header 使用
- 知识星球 API 返回 **401/403** 时会 **invalidate 缓存并重拉一次** CookieCloud（仅 cloud 源）

### 其它

| 变量 | 说明 |
|------|------|
| `EARSS_ZSXQ_USER_AGENT` | 可选；尽量与浏览器一致 |
| `EARSS_ZSXQ_HTTP_TIMEOUT_MS` | 默认 `15000` |
| `EARSS_ZSXQ_LIMIT` | 每轮条数，默认 `20`，**上限 30** |
| `EARSS_ZSXQ_DEFAULT_SCOPE` | 默认 `all`（订阅 URL 的 path 仍优先） |

**不要**把 Cookie / Token 写进 `adapter_config` 或 git。

## 接入 Earss

```bash
# earss 仓库根目录 earss.env
EARSS_SOURCE_PLUGINS=path:../earss_source_zsxq

# 二选一：静态
# EARSS_ZSXQ_ACCESS_TOKEN=你的zsxq_access_token
# 或 EARSS_ZSXQ_COOKIE='zsxq_access_token=...; ...'

# 或 CookieCloud
EARSS_ZSXQ_COOKIE_CLOUD_URL=http://127.0.0.1:4000
EARSS_ZSXQ_COOKIE_CLOUD_UUID=your-uuid
EARSS_ZSXQ_COOKIE_CLOUD_TOKEN=your-server-password
# EARSS_ZSXQ_COOKIE_CLOUD_DOMAIN=zsxq.com
# EARSS_ZSXQ_COOKIE_CLOUD_FORMAT=raw

mix deps.get && mix compile
iex -S mix
```

```elixir
Earss.Source.Registry.list_adapters() |> Enum.map(& &1.id)
# => [..., "zsxq", ...]

EarssSourceZsxq.Config.cookie_source()
# => :static | :cookie_cloud | :none

{:ok, u} = Earss.Reader.create_user("zsxq_demo", "secret")

{:ok, sub} =
  Earss.Reader.subscribe(u, %{
    link: "earss://zsxq/group/88855458825252",
    refresh: true
  })

Earss.Feeds.list_entries(sub.feed) |> Enum.map(& &1.title) |> Enum.take(5)
```

默认刷新间隔：**min 60 / default 120** 分钟。冒烟请 `Feeds.refresh(feed, force: true)`。

Admin：`/admin/sources` 路由向导。

## 独立开发 / 测试

```bash
cd /Users/lllzt/Documents/Alma/earss_source_zsxq
mix deps.get
mix test
```

- `content` / `topics`：fixture 离线（talk / q&a / task / solution）
- `CookieCloud`：Bypass 模拟 `format=raw` / `header`
- `client`：API 信封、`code=1059` 重试、cloud 集成
- `adapter`：`resolve` 规范化、无凭证错误

## 包结构

```
lib/earss_source_zsxq/
  adapter.ex / application.ex / config.ex
  client.ex / cookie_cloud.ex / content.ex / topics.ex
```

## API 摘要

- Base：`https://api.zsxq.com/v2`
- `GET /groups/{id}`
- `GET /groups/{id}/topics?scope=&count=`
- Cookie：`zsxq_access_token=...`（可附带其它 cookie）
- 业务码 `1059`：最多重试 3 次（对齐 RSSHub）

## 风险与合规

- Token / Cookie 会过期 → `:unauthorized` / `{:zsxq_api, _}` / CookieCloud 拉失败
- CookieCloud 与扩展须使用**同一**同步密码，且服务端开启了 admin decrypt（`COOKIE_CLOUD_SERVER_PASSWORD`）
- 限流 → `{:error, {:rate_limited, _}}`
- 需有权访问对应星球；付费内容取决于账号权限
- 仅建议自托管自用，遵守知识星球 ToS 与当地法律

## License

与 Earss 主仓一致（见主仓 `LICENSE`）。
