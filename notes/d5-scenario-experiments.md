# 场景小实验：动态订阅与定时执行

## B. 动态订阅

Lasna 合约：[DynamicPingReactive `0x93ec…59df`](https://lasna.reactscan.net/address/0x93ecf4546aceee98439e98e09ccb862a18cc59df)

| 次数 | Sepolia 源链事件 | Lasna `react()` | 结果 |
| --- | --- | --- | --- |
| 1 | [`ping(123)`](https://sepolia.etherscan.io/tx/0x012077aeb49cfbebab88a1b10c6ad8f63d4d5c1e449822ef2f872f5eaed59f95) | [第一次触发](https://lasna.reactscan.net/tx/0x4b3d6b21fa3a4e55f529418de92cded49e1a7e3067bd082393ba699e88b7b63b) | `seen = 1`，继续订阅 |
| 2 | [`ping(0)`](https://sepolia.etherscan.io/tx/0x932daf199e61983244494c7a6640f3e7511dd2683967731ea89f88bcc972d3a1) | [第二次触发并退订](https://lasna.reactscan.net/tx/0x6e5cc1b08211f1901ff185fcdbfbfa0c47eb1b369515789e2761ad016910e7d4) | `seen = 2`，`active = false` |

防失控：订阅只匹配 Sepolia 上指定 `CampOrigin` 合约、`Ping` 事件和部署钱包；收到 `ping(0)` 后在运行中退订。即使没有停止信号，最多处理 3 次也会自动退订。部署时只存入 0.2 lREACT，合约不会自动追加预算；停止且无欠款后可以取回剩余余额。

## A. 定时执行

Lasna 定时合约：[CronToSepoliaReactiveV2 `0x769a…4984`](https://lasna.reactscan.net/address/0x769a279372dcd2650d0124fdc4f4eb26f8ab4984)

Sepolia 回调合约：[CronSepoliaCallback `0x35b1…0760`](https://sepolia.etherscan.io/address/0x35b1e97b8dea3463e6e0769193e6afc8c7910760)

定时合约订阅 Lasna 的 `Cron100` 事件。每次事件触发 `react()`，再通过回调代理调用 Sepolia 上的 `onCron()`。

| 次数 | Lasna `react()` 交易 | Sepolia 回调交易 | 结果 |
| --- | --- | --- | --- |
| 1 | [第一次定时触发](https://lasna.reactscan.net/tx/0xecb430d25064854807d4cb057eedd79aa4b06a1815193671eecd368fe8b03aed) | [第一次 `onCron()`](https://sepolia.etherscan.io/tx/0x7020a245cc4f8d289374bed3ef8c85336d695891703b3c2fd7c5ed24eb9448da) | `scheduled = 1`，回调 `count = 1` |
| 2 | [第二次定时触发并退订](https://lasna.reactscan.net/tx/0x65f7dd8bdcde0b4dd36254e469880d218c5337bf08e80f85e15f850b92f06e74) | [第二次 `onCron()`](https://sepolia.etherscan.io/tx/0x583e376a18d51934ac4a48bdc1ab348de4309996229184c7afbe169ba6ce7071) | `scheduled = 2`，回调 `count = 2`，`active = false` |

防失控：最多处理 2 次 Cron 事件，达到上限自动退订；所有者也可以提前调用 `stop()`。定时合约预存 0.09 lREACT，回调合约预存 0.01 Sepolia ETH，均不会自动追加预算。停止且无欠款后，可以取回剩余余额。
