# CuePlayer

音の再生位置に合わせて BLE 機器を動かす iPhone アプリ（個人用）。
対象の機器は U.F.O. TW と A10 サイクロン SA。今は導入経路を確かめる骨組みだけで、中身はまだ無い。

## 構成
- `Core/` : SwiftPM の package `PlayerCore`（Foundation だけ。Linux でも試験できる）
- `App/` : SwiftUI アプリ。project は `App/project.yml` から XcodeGen で生成する
- `.github/workflows/build.yml` : 試験と build

## build の流れ
GitHub Actions（main への push か手動実行）で `PlayerCore` を試験し、macOS で未署名の
`CuePlayer-unsigned.ipa` を作って artifact に置く。署名と導入は手元の Sideloadly で行う。

音声や利用者のデータは入っていない。
