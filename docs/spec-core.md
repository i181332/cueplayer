# 核（PlayerCore）の仕様

Foundation だけの Swift package。UI・音・Bluetooth に依存しない純粋な判断を置く。Linux でも `swift test` が通ること。
型はすべて `public`（memberwise の `public init` を持つ）、値型は `Equatable` と `Sendable`（closure を持つ `ScriptFormat` は `Sendable` だけ）。エラーは下の決まったコードで表し、握りつぶさない。

## 1. 考え方（ずれない・止まらない）
- 機器へ送る値は、毎回「音の時刻 t の時点で CSV が指す状態」から求める。行を順に送る方式は取らない。遅れても次の周回で正しい状態に戻り、ずれが溜まらない。
- 書込みは溜めない。機器ごとに「最新の値」を1つだけ持ち、前の書込みが済んでから送る（§6）。

## 2. 命令と台本
```swift
enum ActuatorCommand { case rotate(speed: Int, clockwise: Bool) }   // speed は 0...100。系統が増えたら case を足す
extension ActuatorCommand { var stopped: ActuatorCommand }            // 同じ種類の停止（rotate なら speed 0, clockwise false）
struct ScriptRow { let time: Double; let commands: [ActuatorCommand] } // time は秒。commands は台本のチャンネル順（左, 右）
struct Script { let formatID: String; let channelCount: Int; let rows: [ScriptRow] } // rows は time の昇順
```

## 3. 形式（足せる作り）
```swift
struct ScriptFormat {
  let id: String; let displayName: String
  let columnCount: Int            // 時刻の列を含む
  let timeUnit: Double            // 時刻の列に掛けて秒にする値
  let channelCount: Int
  let decode: @Sendable ([Double]) -> [ActuatorCommand]?   // 時刻を除いた列 → 命令。範囲外は nil
}
struct ScriptFormatRegistry { static let standard: ScriptFormatRegistry
  init(_ formats: [ScriptFormat]); func format(id: String) -> ScriptFormat?
  func detect(columnCount: Int) -> ScriptFormat?   // 列数が一致する形式のうち、登録の順で最初の物（順番が優先順位。同じ列数の形式を後ろに足しても、既存の判定は変わらない）
  var all: [ScriptFormat] }
```
standard に入れる形式（形式の追加は、この一覧に1つ足すだけ）:
- `A10CycloneSA_UFOSA`: 3列 `時刻, 向き, 速さ`、timeUnit 0.1、1チャンネル。
- `UFO_TW`: 5列 `時刻, 向きL, 速さL, 向きR, 速さR`、timeUnit 0.1、2チャンネル。
- 向きは 1 が時計回り、0 が反時計回り。それ以外は範囲外。速さは 0...100 の整数値（小数部があれば範囲外）。

## 4. 読込
```swift
struct ParseReport { let script: Script; let skippedLines: [Int]; let detected: Bool } // skippedLines は 1 始まりの行番号
enum ScriptError: Error { case emptyScript, unknownFormat, undetectable(columnCount: Int), columnMismatch(expected: Int, found: Int) }
// コード: EMPTY_SCRIPT / UNKNOWN_FORMAT / UNDETECTABLE_FORMAT / COLUMN_MISMATCH（`var code: String`）
enum ScriptParser { static func parse(_ data: Data, formatID: String?, registry: ScriptFormatRegistry = .standard) throws -> ParseReport }
```
規則（実 CSV 42件の事実に合わせる: 整数のみ、BOM あり/なし、CRLF/LF、末尾改行あり/なし、同時刻の重複あり、最初の時刻は 0 と限らない、最後は速さ 0）:
0. 判定の順: 有効なデータ行が1つも無い file は、形式の指定に関係なく `emptyScript`（規則4より先）。
1. UTF-8 として読む（不正な byte は置換文字にして読み進める。その行は数値にならず飛ばされる）。先頭の BOM は除く。改行は CRLF と LF の両方。空白だけの行は飛ばす（skipped に数えない）。
2. `,` で分け、各列の前後の空白を除く。数値は地域設定に依存しない読み方（`.` が小数点）。
3. 最初の列が数値でない行、時刻が負・nan・無限大の行は飛ばして skipped に入れる（見出しへの耐性）。skipped の行番号は、空行も数えた file 上の行（1 始まり）。
4. 形式の決め方: 「基準の行」は、列数が registry のどれかの形式に合う最初のデータ行（数字で始まる見出しが先頭にあっても読める）。`formatID` が nil なら、基準の行の列数で `detect`。基準の行が無ければ、最初のデータ行の列数で `undetectable`。`formatID` があってもその形式の列数と基準の行（無ければ最初のデータ行）の列数が違えば `columnMismatch`（Windows 版は黙って無視・無送信だった。ここでは明示する。呼ぶ側は自動判定へ切り替えられる）。未知の id は `unknownFormat`。
5. 列数が形式と違う行、値が数値でない行、`decode` が nil の行は飛ばして skipped に入れる。
6. time の昇順に安定に並べる。同じ時刻の行は両方 `rows` に残し、後の行が有効（`ScriptCursor` が最後の行を返す。Windows 版と同じ結果）。
7. 有効な行が 0 なら `emptyScript`。

## 5. 時刻から状態へ
```swift
enum ScriptCursor { static func index(at t: Double, in script: Script) -> Int? }  // time <= t の最後の行。無ければ nil。二分探索
enum ChannelMapper { static func map(_ commands: [ActuatorCommand]?, deviceChannels: Int, swap: Bool, idle: ActuatorCommand) -> [ActuatorCommand] }
enum SyncClock { static func scriptTime(playerTime: Double, outputLatency: Double, userOffset: Double, loopDuration: Double? = nil) -> Double }
// t = playerTime - outputLatency + userOffset。t < 0 で loopDuration（1曲ループ中の曲の長さ。正の値）があれば t + loopDuration を返す
// （ループの継ぎ目では、耳にはまだ前の周の末尾が聞こえているため）。それでも負なら負のまま返す（→ 最初の行より前 → idle）。
```
ChannelMapper（返す数は必ず deviceChannels）:
- commands が nil（最初の行より前、再生していない）: すべて `idle`。Windows 版は何も送らず直前の動きが続いたが、ここでは止める。
- 台本 1ch: 全チャンネルに同じ命令。swap は効かない。
- 台本 2ch・機器 2ch: そのまま。swap なら左右を入れ替える。
- 台本 2ch・機器 1ch: 左。swap なら右。
- それ以外の組は、台本の先頭から機器の数だけ取り、足りない分は `idle`。

## 6. 機器の定義と byte 化（足せる作り）
```swift
struct DeviceProfile: Codable { let id, displayName: String; let advertisedNames: [String]   // 完全一致
  let serviceUUID, writeCharacteristicUUID: String; let channelCount: Int
  let encoder: String; let params: [String: Int]; let keepaliveSeconds: Double }
struct DeviceCatalog { init(json: Data, encoders: EncoderRegistry = .standard) throws; static func bundled() throws -> DeviceCatalog
  var profiles: [DeviceProfile]; func profile(advertisedName: String) -> DeviceProfile?; func profile(id: String) -> DeviceProfile? }
protocol CommandEncoder: Sendable { var channelCount: Int { get }; var idleCommand: ActuatorCommand { get }   // この系統の「止まっている」命令
  func encode(_ commands: [ActuatorCommand]) throws -> [UInt8] }   // 扱えない種類の命令は unsupportedCommand
struct EncoderRegistry { static let standard: EncoderRegistry; func encoder(for profile: DeviceProfile) throws -> CommandEncoder }
enum DeviceError: Error { case unknownEncoder(String), missingParam(String), channelMismatch(expected: Int, found: Int), unsupportedCommand, invalidCatalog }
// コード: UNKNOWN_ENCODER / MISSING_PARAM / CHANNEL_MISMATCH / UNSUPPORTED_COMMAND / INVALID_CATALOG（`var code: String`）
// 中身: unknownEncoder は encoder の名前、missingParam は params の鍵（例 "deviceByte"）、channelMismatch の expected は encoder が求める数
```
- `DeviceProfile` には `writeWithResponse: Bool` も持たせる（json に無ければ true。Vorze は応答ありで書く。応答なしの機器では完了の通知が来ないので、App 側が書いた直後に `writeCompleted` を呼ぶ）。
- catalog は読込の時に全件を検査し、1件でも誤りがあれば `invalidCatalog`: encoder が引けない（未知の名前・params 不足・範囲外）、`channelCount` が encoder の `channelCount` と違う、`keepaliveSeconds` が 0 以下、`advertisedNames` が空、id の重複。誤った定義が「送る時に毎回失敗して停止も送れない」形で残らないようにする。
- 既存の encoder は、自分の種類でない命令に `unsupportedCommand` を投げる（命令の種類を足しても、既存の encoder の file は変えずに済む）。
- 同じ系統の機器の追加は `Resources/devices.json` に1件足すだけ。新しい系統は `CommandEncoder` の file を1つ足して `EncoderRegistry.standard` に登録する。
- `devices.json`（package の resource。最上位は `DeviceProfile` の配列）の初期の中身。service は `40ee1111-63ec-4b7f-8ce7-712efd55b90e`、書込み先は `40ee2222-63ec-4b7f-8ce7-712efd55b90e`、keepalive は 5 秒:
  - `vorze-cyclone-sa`: 名前 `CycSA`、1ch、encoder `vorze.rotate.single`、params `deviceByte: 1`
  - `vorze-ufo-sa`: 名前 `UFOSA`、1ch、`vorze.rotate.single`、`deviceByte: 2`
  - `vorze-ufo-tw`: 名前 `UFO-TW` / `UFO-` / `UFO `（末尾に空白）、2ch、`vorze.rotate.dual`、`deviceByte: 5`
- 回転の 1 byte `d`: `v = min(max(speed, 0), 99)`。`v == 0` なら `0x80`。それ以外は `(clockwise ? 0x80 : 0) | v`。
- `vorze.rotate.single`: `[deviceByte, 0x01, d]`。`vorze.rotate.dual`: `[deviceByte, dL, dR]`。命令の数が合わなければ `channelMismatch`。
- 照合する値（式から計算。停止3種と `01 01 B2` は Buttplug の試験にもある）: 停止は `01 01 80` / `02 01 80` / `05 80 80`。時計回り 50 は `01 01 B2`、反時計回り 50 は `01 01 32`。TW の左=時計回り 100・右=反時計回り 1 は `05 E3 01`。

## 7. 書込みの門（WriteGate）
機器1台につき1つ。`now` は呼ぶ側が渡す**単調に増える時計**の秒（再生位置は渡さない。巻き戻しで打ち切りと keepalive が狂うため）。
```swift
enum GateAction { case none, write([UInt8]), stalled }
struct WriteGate { init(keepaliveSeconds: Double, writeTimeoutSeconds: Double, maxConsecutiveFailures: Int)
  static let defaultKeepaliveSeconds = 5.0, defaultWriteTimeoutSeconds = 2.0, defaultMaxConsecutiveFailures = 3
  mutating func submit(_ payload: [UInt8], now: Double) -> GateAction
  mutating func writeCompleted(now: Double) -> GateAction
  mutating func writeFailed(now: Double) -> GateAction
  mutating func tick(now: Double) -> GateAction
  mutating func reset()
  var isSettled: Bool { get } }
```
持つ状態: 書込み中の物と `write` を返した時刻、最後に**送り終えた**物（`writeCompleted` で初めて決まる）、最新の望み（最後に submit された物）、連続の失敗の数、stalled を出したか。
- `submit`: 最新の望みを置き換える。書込み中なら `none`。書込み中でなければ、望みが「最後に送り終えた物」と違う時だけ `write`（書込み中になる）。同じなら `none`。
- `writeCompleted`: 書込み中の物を「最後に送り終えた物」にし、連続の失敗を 0 に戻し、書込み中を解く。最新の望みがそれと違えば `write`。同じなら `none`。stalled を出した後に来た場合は何も変えず `none`（`reset` まで書込み中のまま）。
- `writeFailed`: 書込み中を解き、「最後に送り終えた物」を忘れ、連続の失敗を 1 増やす。`maxConsecutiveFailures` に達したら `stalled`（1回だけ。以後は `reset` まで何を呼ばれても `none`）。達していなければ、最新の望みをすぐ `write`（送り直し）。stalled を出した後に来た場合は `none`。
- `tick`: 書込み中で、その `write` を返した時刻から `writeTimeoutSeconds` 以上（ちょうどを含む）たっていれば `stalled`（1回だけ。書込み中のまま残り、`reset` で解ける。呼ぶ側は切断して再接続する）。書込み中でなく、最後に `write` を返した時刻から `keepaliveSeconds` 以上（ちょうどを含む）たっていて、送り終えた物があれば、**最新の望み**を `write`（送り終えた物と同じ値の送り直しになる。古い値を送ることはない）。それ以外は `none`。
- 書込み中でない時に来た `writeCompleted` / `writeFailed`（`reset` の後に遅れて届いた通知など）は、何も変えず `none`。
- `reset`: 切断時に呼ぶ。最新の望みも含めてすべて忘れる。再接続後の最初の `submit` は必ず `write` になる。
- `isSettled`: 書込み中でなく、最新の望みがあり、それが「最後に送り終えた物」と同じ時だけ true。「停止が機器に届いた」ことを確かめるのに使う。

## 8. 呼ぶ側（App）の約束
核はこの約束を前提にしている。約束を破ると「止まるべき時に止まらない」になる。
1. つながっている機器ごとに、周回（20ms 前後）のたびに**今の状態を必ず submit** する。再生していない・一時停止中・音の中断中・最初の行より前は、その系統の idle を submit する。submit を止めて tick だけ回すことはしない（動いている値を keepalive が送り続けるため）。
2. 周回のたびに `tick` も呼ぶ。`write` が返ったら1回だけ機器へ書き、結果で `writeCompleted` か `writeFailed` を呼ぶ。
3. `stalled` が返ったら切断し、`reset` して再接続する。再接続できたら約束1に戻る（最初の submit が必ず書かれるので、音の位置に合った状態か idle が届く）。
4. 自分から切断する・アプリが止まる前には、idle を submit し、`isSettled` が true になるのを短い期限つきで待つ。
5. アプリが中断から戻った直後は、機器ごとに `reset` してから周回を再開する（中断の間に進んだ時計で、不要な打ち切りを出さないため）。

## 9. 試験
- 公開する試験データは作り物だけ（`Core/Tests/PlayerCoreTests/Fixtures/*.csv`）。実 CSV の事実（§4 の括弧）をすべて再現する。作品名や実データの写しは入れない。
- 実行: `swift test --package-path Core`（GitHub Actions の Linux で回る。手元の PC には Swift が無い）。
