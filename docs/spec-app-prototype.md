# 試作（第1段）の仕様

目的: 「画面ロックのまま30分、音も機器も止まらず、ずれが溜まらない」を実機で確かめる。画面は確認用の1枚だけ。本体の画面（アルバムなど）は第2段。

## 1. 構成（依存は上から下へだけ）
- `Core/`（PlayerCore）: 純粋な判断。試験は Linux で回る。
- `App/Sources/Ports/`: 外とのつなぎの型（protocol）。
- `App/Sources/Adapters/`: AVFoundation・CoreBluetooth・file の実物。判断は書かない。
- `App/Sources/Engine/`: 手順の組み立て（周回）。
- `App/Sources/UI/`: SwiftUI。状態の写しを表示し、操作を Engine へ渡すだけ。
- App は Swift 5 言語モード（CoreBluetooth の delegate を1本の直列 queue に閉じ込める作りにし、手元で compile できない間の往復を減らす）。Core は Swift 6 のまま。

## 2. 核への追加: DeviceSession（`docs/spec-core.md` §8 の約束を code にする）
機器1台ぶんの「今の状態を決めて門に通す」を1か所にまとめる。App はこれを周回ごとに呼ぶだけになる。
```swift
struct PlaybackSnapshot { let playerTime: Double; let isPlaying: Bool      // isPlaying は「音が実際に進んでいる」
  let outputLatency: Double; let userOffset: Double; let loopDuration: Double? }
struct DeviceSession {
  init(profile: DeviceProfile, encoders: EncoderRegistry = .standard,
       writeTimeoutSeconds: Double = WriteGate.defaultWriteTimeoutSeconds,
       maxConsecutiveFailures: Int = WriteGate.defaultMaxConsecutiveFailures) throws
  let profile: DeviceProfile
  var script: Script?          // この機器に割り当てた台本。nil なら常に idle
  var swap: Bool               // 左右反転
  var manualOverride: [ActuatorCommand]?   // 機器のテスト用。nil でなければ台本より優先（数が channelCount と違えば channelMismatch）
  mutating func step(_ snapshot: PlaybackSnapshot, now: Double) throws -> GateAction
  mutating func writeCompleted(now: Double) -> GateAction
  mutating func writeFailed(now: Double) -> GateAction
  mutating func reset()
  var isSettled: Bool { get }
  func desiredCommands(_ snapshot: PlaybackSnapshot) -> [ActuatorCommand]   // step が使う「今の状態」。表示と試験用
}
```
- `desiredCommands`: `manualOverride` があればそれ。無ければ、`isPlaying` が false か `script` が nil なら全チャンネル idle。それ以外は `SyncClock.scriptTime` → `ScriptCursor.index` → `ChannelMapper.map`（idle は encoder の `idleCommand`、チャンネル数は profile の `channelCount`）。
- `step`: `desiredCommands` を encode し、`gate.submit`。`none` だった時だけ `gate.tick` を呼び、その結果を返す。1回の step が返す動作は最大1つ。keepalive は profile の `keepaliveSeconds`。
- ほかの method は門へそのまま渡す。

## 3. Ports
```swift
protocol AudioPort: AnyObject {            // 実物: AVAudioPlayer + AVAudioSession(.playback)
  func load(url: URL) throws; func play(); func pause(); func seek(to seconds: Double)
  var currentTime: Double { get }; var duration: Double { get }
  var isAdvancing: Bool { get }             // 再生中で、中断されていない
  var outputLatency: Double { get }; var routeName: String { get }   // 出力先の名前（調整値の鍵）
  var loops: Bool { get set }               // 1曲ループ
  var onEvent: ((AudioEvent) -> Void)? { get set } }
enum AudioEvent { case interruptionBegan, interruptionEnded(shouldResume: Bool), routeChanged(String), finished, failed(String) }

protocol DeviceLinkPort: AnyObject {       // 実物: CoreBluetooth
  func startScan(); func stopScan()
  func connect(_ id: UUID); func disconnect(_ id: UUID)
  func write(_ bytes: [UInt8], to id: UUID, withResponse: Bool)
  var onEvent: ((DeviceLinkEvent) -> Void)? { get set } }
enum DeviceLinkEvent { case bluetoothState(String), discovered(id: UUID, name: String), ready(id: UUID, name: String),
  disconnected(id: UUID, reason: String?), writeCompleted(id: UUID), writeFailed(id: UUID, reason: String) }

protocol ClockPort { var now: Double { get } }      // 単調な時計（実物: ProcessInfo.systemUptime）
protocol LogPort { func log(_ code: String, _ message: String) }   // 実物: Documents/logs/yyyyMMdd.log に追記
```

## 4. Adapters の要点
- **音**: session は `.playback`。中断（着信・Siri）と出力先の変更を event で知らせる。イヤホンが抜けたら iOS の作法どおり一時停止する。ロック画面の再生／一時停止の操作に応える（MPRemoteCommandCenter）。
- **Bluetooth**:
  - `CBCentralManager` は専用の直列 queue で作り、復元の鍵（restore identifier）を付ける。
  - scan は service を指定せず、広告名が `DeviceCatalog` に完全一致する物だけを `discovered` にする（広告に service が載るか未確認のため）。前面でだけ行う。
  - 接続したら service と書込み先を見つけてから `ready`。書込みは、profile が応答ありでも characteristic が対応していなければ応答なしに切り替え、その時は書いた直後に `writeCompleted` を出す。
  - 切断されたら、同じ識別子へ期限なしの `connect` を出し直す（背景でも iOS が見つけ次第つなぐ）。つないだ機器の識別子と profile の id は保存し、次の起動で `retrievePeripherals` から戻す。
- **file**: 取り込んだ音と CSV は Documents の `Library/` に写す（「ファイル」アプリから見える。更新で消えない）。設定（最後の曲、CSV、反転、出力先ごとの調整値、覚えた機器）は Documents の `settings.json`。
- **記録**: 接続・切断・打ち切り・書込みの失敗・中断・出力先の変更・周回の遅れ（下記）を1行ずつ。60秒ごとに要約（書いた回数、失敗の数、周回の最大間隔）。

## 5. Engine（周回）
- 専用の直列 queue の上で、20ms ごとの timer（背景でも音の再生中は動く）。機器・門・台本の状態はこの queue だけが触る。UI へは 0.25 秒ごとに状態の写しを main へ渡す。
- 1周: 音から `PlaybackSnapshot` を作る → `ready` の機器ごとに `session.step` → `write` なら `DeviceLinkPort.write` → `stalled` なら切断して `reset`、再接続を待つ。
- event の扱い: `writeCompleted` / `writeFailed` は該当の session へ渡し、返った動作を同じように処理する。`disconnected` は `reset`。`ready` は `reset` してから周回に入れる。アプリが中断から戻ったら全 session を `reset`。
- 周回の間隔が 100ms を超えたら記録する（「ずれ」の実測）。
- 自分から切断する時と、アプリが終わる通知を受けた時は、idle を通して `isSettled` を最大 0.5 秒待つ。
- 出力先ごとの調整値（-500〜+500ms、既定 0）は `routeName` を鍵に保存し、出力先が変わったら読み直す。

## 6. 画面（1枚、iPhone SE の幅）
- 音の file と CSV の取り込み（「ファイル」から選ぶ）、選んだ名前の表示、CSV の形式（自動判定の結果）と飛ばした行数。
- 機器: 探す、見つかった物の一覧、つなぐ／切る、状態（探している／接続中／準備完了／再接続中）、左右反転、テスト（各チャンネルを速さ 30 で 1 秒、向きを選べる）。
- 再生／一時停止、位置のスライダ、1曲ループの切替、今の出力先と遅れ（ms）、調整値のスライダ。
- 今送っている値（機器ごとに、向きと速さ）と、直近の記録 20 行。
- エラーは決まったコードと短い説明で画面に出す。

## 7. 実機で確かめる項目（合格の基準）
1. 機器名が見つかる（`CycSA`、`UFO-TW` など）。違う名前なら記録に出るので、`devices.json` に足す。
2. 応答ありで書ける。向きの bit と実際の回転方向、左右の対応。
3. 画面ロックのまま30分: 記録に打ち切り・失敗・100ms 超の周回が無い（あれば回数と状況）。
4. 機器の電源を切って入れ直す → 自動で戻り、音の位置の動きになる。
5. 一時停止、着信、イヤホン抜けで機器が止まる。再開で戻る。
6. 出力先を変えても（スピーカー／有線／無線）ずれを感じない。感じるなら調整値で合うか。
