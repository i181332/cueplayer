import SwiftUI

// 機器の一覧と操作。
struct DeviceSection: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        GroupBox("機器") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Bluetooth: \(model.state.bluetoothState)")
                Button(model.state.isScanning ? "探すのを止める" : "探す") { model.toggleScan() }
                if model.state.isScanning {
                    Text("探しています")
                }
                Toggle("左右反転", isOn: swap)
                ForEach(model.state.devices) { device in
                    Divider()
                    DeviceRow(model: model, device: device)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var swap: Binding<Bool> {
        Binding(get: { model.state.swap }, set: { model.setSwap($0) })
    }
}

private struct DeviceRow: View {
    let model: PlayerViewModel
    let device: DeviceState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading) {
                    Text(device.name)
                    Text(device.status.rawValue)
                        .font(.caption)
                }
                Spacer()
                connectionButton
            }
            if let text = device.commandText {
                Text(text)
                    .font(.caption)
            }
            if device.status == .ready {
                ForEach(device.channelNames.indices, id: \.self) { channel in
                    testButtons(channel: channel)
                }
            }
        }
    }

    @ViewBuilder
    private var connectionButton: some View {
        switch device.status {
        case .found, .disconnected:
            Button("つなぐ") { model.connect(device.id) }
        case .connecting, .ready, .reconnecting:
            Button("切る") { model.disconnect(device.id) }
        case .disconnecting:
            EmptyView()
        }
    }

    private func testButtons(channel: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("テスト（\(device.channelNames[channel])）")
                .font(.caption)
            HStack {
                Button("時計回り") {
                    model.test(id: device.id, channel: channel, clockwise: true)
                }
                Button("反時計回り") {
                    model.test(id: device.id, channel: channel, clockwise: false)
                }
            }
            .buttonStyle(.bordered)
        }
    }
}
