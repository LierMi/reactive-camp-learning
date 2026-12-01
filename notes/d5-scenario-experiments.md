# 场景小实验：动态订阅与定时执行

## B. 动态订阅

Lasna 合约：[DynamicPingReactive `0x93ec…59df`](https://lasna.reactscan.net/address/0x93ecf4546aceee98439e98e09ccb862a18cc59df)

| 次数 | Sepolia 源链事件 | Lasna `react()` | 结果 |
| --- | --- | --- | --- |
| 1 | [`ping(123)`](https://sepolia.etherscan.io/tx/0x012077aeb49cfbebab88a1b10c6ad8f63d4d5c1e449822ef2f872f5eaed59f95) | [第一次触发](https://lasna.reactscan.net/tx/0x4b3d6b21fa3a4e55f529418de92cded49e1a7e3067bd082393ba699e88b7b63b) | `seen = 1`，继续订阅 |
| 2 | [`ping(0)`](https://sepolia.etherscan.io/tx/0x932daf199e61983244494c7a6640f3e7511dd2683967731ea89f88bcc972d3a1) | [第二次触发并退订](https://lasna.reactscan.net/tx/0x6e5cc1b08211f1901ff185fcdbfbfa0c47eb1b369515789e2761ad016910e7d4) | `seen = 2`，`active = false` |

防失控：订阅只匹配 Sepolia 上指定 `CampOrigin` 合约、`Ping` 事件和部署钱包；收到 `ping(0)` 后在运行中退订。即使没有停止信号，最多处理 3 次也会自动退订。部署时只存入 0.2 lREACT，合约不会自动追加预算；停止且无欠款后可以取回剩余余额。
