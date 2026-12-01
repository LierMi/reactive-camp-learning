# 场景小实验：动态订阅与定时执行

## B. 动态订阅

Lasna 合约：[DynamicPingReactive `0x93ec…59df`](https://lasna.reactscan.net/address/0x93ecf4546aceee98439e98e09ccb862a18cc59df)

| 次数 | Sepolia 源链事件 | Lasna `react()` | 结果 |
| --- | --- | --- | --- |
| 1 | [`ping(123)`](https://sepolia.etherscan.io/tx/0x012077aeb49cfbebab88a1b10c6ad8f63d4d5c1e449822ef2f872f5eaed59f95) | [第一次触发](https://lasna.reactscan.net/tx/0x4b3d6b21fa3a4e55f529418de92cded49e1a7e3067bd082393ba699e88b7b63b) | `seen = 1`，继续订阅 |
| 2 | [`ping(0)`](https://sepolia.etherscan.io/tx/0x932daf199e61983244494c7a6640f3e7511dd2683967731ea89f88bcc972d3a1) | [第二次触发并退订](https://lasna.reactscan.net/tx/0x6e5cc1b08211f1901ff185fcdbfbfa0c47eb1b369515789e2761ad016910e7d4) | `seen = 2`，`active = false` |

防失控：订阅只匹配 Sepolia 上指定 `CampOrigin` 合约、`Ping` 事件和部署钱包；收到 `ping(0)` 后在运行中退订。即使没有停止信号，最多处理 3 次也会自动退订。部署时只存入 0.2 lREACT，合约不会自动追加预算；停止且无欠款后可以取回剩余余额。

## A. 定时执行

Lasna 合约：[CronSelfCallback `0xa6a4…5a9d`](https://lasna.reactscan.net/address/0xa6a44b592901e504e54f542583ea3ddcee045a9d)

订阅 Lasna 的 `Cron100` 事件，约每 100 个区块触发一次 `react()`；每次向自身发出一次 `onCron()` 回调请求。

| 次数 | Lasna `react()` 交易 | 结果 |
| --- | --- | --- |
| 1 | [第一次定时触发](https://lasna.reactscan.net/tx/0x7a98a1104a3da15def8b85a6bed20c62e8518fd4bad05b6f1dd3e05b382c34ab) | `scheduled = 1`，发出 `CallbackRequest` |
| 2 | [第二次定时触发](https://lasna.reactscan.net/tx/0x4abe9febf1daecb2fe62d0f231506cd3feac33558a5698ef8c77cb7325d0b637) | `scheduled = 2`，发出 `CallbackRequest` |
| 3 | [第三次触发并退订](https://lasna.reactscan.net/tx/0xa97dff73d1e1895b26f95f76695266296bcc616b10cb22d12085914cf01e7a36) | `scheduled = 3`，`active = false`，发出 `Unsubscribe` |

回调状态：上述请求在 Reactscan 显示 `Awaiting Relay`，尚未产生目标交易；因此目前只确认定时触发与回调请求，尚未确认 `onCron()` 执行。

防失控：最多执行 3 次后自动退订；合约所有者也可以提前调用 `stop()`。部署时只存入 0.3 lREACT，合约不会自动追加预算。停止、回调完成且无欠款后才允许提取剩余余额。
