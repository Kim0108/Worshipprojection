import SwiftUI

struct ProjectionLayoutSettingsView: View {
    let isCompact: Bool
    @Binding var isLayoutEditing: Bool
    @Binding var isLeftPanelHidden: Bool
    @Binding var ipadLivePreviewHeight: Double
    @Binding var iphoneLivePreviewHeight: Double
    @Binding var segmentColumnCount: Int
    @Binding var segmentCardHeight: Double

    var body: some View {
        Form {
            Section("調整") {
                Toggle("調整版面", isOn: $isLayoutEditing)
                if !isCompact {
                    Toggle("顯示左側管理欄", isOn: Binding(
                        get: { !isLeftPanelHidden },
                        set: { isLeftPanelHidden = !$0 }
                    ))
                }
            }

            Section("Live 預覽") {
                Picker("預覽大小", selection: previewSizeBinding) {
                    Text("小").tag(PreviewSize.small)
                    Text("中").tag(PreviewSize.medium)
                    Text("大").tag(PreviewSize.large)
                    Text("自訂").tag(PreviewSize.custom)
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("高度")
                    Slider(
                        value: currentPreviewHeightBinding,
                        in: isCompact ? 160...340 : 240...520,
                        step: 10
                    )
                    Text("\(Int(currentPreviewHeight))")
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            }

            Section("段落按鈕") {
                Picker("欄數", selection: $segmentColumnCount) {
                    Text("2").tag(2)
                    Text("3").tag(3)
                    Text("4").tag(4)
                }
                .pickerStyle(.segmented)

                Picker("大小", selection: segmentCardSizeBinding) {
                    Text("小").tag(SegmentCardSize.small)
                    Text("中").tag(SegmentCardSize.medium)
                    Text("大").tag(SegmentCardSize.large)
                    Text("自訂").tag(SegmentCardSize.custom)
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("高度")
                    Slider(value: $segmentCardHeight, in: 56...120, step: 4)
                    Text("\(Int(segmentCardHeight))")
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            }

            Section {
                Button {
                    resetLayoutSettings()
                } label: {
                    Label("重設版面", systemImage: "arrow.counterclockwise")
                }
            }
        }
    }

    private var currentPreviewHeightBinding: Binding<Double> {
        Binding(
            get: { currentPreviewHeight },
            set: { setPreviewHeight($0) }
        )
    }

    private var previewSizeBinding: Binding<PreviewSize> {
        Binding(
            get: { PreviewSize(height: currentPreviewHeight, isCompact: isCompact) },
            set: { size in
                if let height = size.height(isCompact: isCompact) {
                    setPreviewHeight(height)
                }
            }
        )
    }

    private var segmentCardSizeBinding: Binding<SegmentCardSize> {
        Binding(
            get: { SegmentCardSize(height: segmentCardHeight) },
            set: { size in
                if let height = size.height {
                    segmentCardHeight = height
                }
            }
        )
    }

    private func resetLayoutSettings() {
        withAnimation(.easeInOut(duration: 0.2)) {
            ipadLivePreviewHeight = 320
            iphoneLivePreviewHeight = 230
            segmentColumnCount = 3
            segmentCardHeight = 80
            isLeftPanelHidden = false
            isLayoutEditing = false
        }
    }

    private var currentPreviewHeight: Double {
        isCompact ? iphoneLivePreviewHeight : ipadLivePreviewHeight
    }

    private func setPreviewHeight(_ height: Double) {
        if isCompact { iphoneLivePreviewHeight = height }
        else { ipadLivePreviewHeight = height }
    }
}

private enum PreviewSize: Hashable {
    case small
    case medium
    case large
    case custom

    init(height: Double, isCompact: Bool) {
        let small = isCompact ? 180.0 : 260.0
        let medium = isCompact ? 230.0 : 320.0
        let large = isCompact ? 300.0 : 420.0
        if abs(height - small) < 1 {
            self = .small
        } else if abs(height - medium) < 1 {
            self = .medium
        } else if abs(height - large) < 1 {
            self = .large
        } else {
            self = .custom
        }
    }

    func height(isCompact: Bool) -> Double? {
        switch self {
        case .small:
            isCompact ? 180 : 260
        case .medium:
            isCompact ? 230 : 320
        case .large:
            isCompact ? 300 : 420
        case .custom:
            nil
        }
    }
}

private enum SegmentCardSize: Hashable {
    case small
    case medium
    case large
    case custom

    init(height: Double) {
        if abs(height - 64) < 1 {
            self = .small
        } else if abs(height - 80) < 1 {
            self = .medium
        } else if abs(height - 104) < 1 {
            self = .large
        } else {
            self = .custom
        }
    }

    var height: Double? {
        switch self {
        case .small:
            64
        case .medium:
            80
        case .large:
            104
        case .custom:
            nil
        }
    }
}
