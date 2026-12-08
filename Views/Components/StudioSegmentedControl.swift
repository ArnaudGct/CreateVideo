import SwiftUI

/// Sélection d’un onglet ou d’un mode, d’après « Pomodoro / Chronomètre » dans Tracker.
struct StudioSegmentedControl<Value: Hashable>: View {
  let label: String
  @Binding var selection: Value
  let options: [(value: Value, title: String, icon: String)]

  @FocusState private var hasFocus: Bool
  @State private var selectedByPointer = false
  @Environment(\.layoutDirection) private var layoutDirection

  var body: some View {
    if #available(macOS 14.0, *) {
      segments
        .focusEffectDisabled(selectedByPointer)
        .onKeyPress(.leftArrow) { move(right: false); return .handled }
        .onKeyPress(.rightArrow) { move(right: true); return .handled }
    } else {
      segments.onMoveCommand { direction in
        if direction == .left || direction == .right { move(right: direction == .right) }
      }
    }
  }

  private var segments: some View {
    HStack(spacing: 2) {
      ForEach(options, id: \.value) { option in
        let selected = selection == option.value
        Button {
          selectedByPointer = NSApp.currentEvent?.type != .keyDown
          selection = option.value
          hasFocus = true
        } label: {
          HStack(spacing: 6) {
            Image(systemName: option.icon)
              .font(.system(size: 13, weight: .medium))
              .frame(width: 15, height: 15)
              .foregroundStyle(selected ? Studio.link : Palette.muted)
              .accessibilityHidden(true)
            Text(verbatim: option.title)
              .font(.custom("Outfit-Medium", size: 13))
              .foregroundStyle(selected ? Palette.text : Palette.muted)
          }
          .padding(.horizontal, 10)
          .frame(minHeight: 29)
          .background {
            if selected {
              RoundedRectangle(cornerRadius: 6)
                .fill(Palette.surface)
                .shadow(color: Color(.sRGB, red: 0.078, green: 0.086, blue: 0.192, opacity: 0.15),
                        radius: 1, y: 1)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .padding(3)
    .background(Palette.track, in: RoundedRectangle(cornerRadius: 8))
    .focusable()
    .focused($hasFocus)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(label)
    .onChange(of: hasFocus) { if !$0 { selectedByPointer = false } }
  }

  private func move(right: Bool) {
    guard let index = options.firstIndex(where: { $0.value == selection }) else { return }
    selectedByPointer = false
    let forward = right == (layoutDirection == .leftToRight)
    selection = options[(index + (forward ? 1 : -1) + options.count) % options.count].value
  }
}

private enum Palette {
  static let track = Studio.color(0xeeeeef, 0x222222)
  static let surface = Studio.color(0xffffff, 0x161616)
  static let text = Studio.color(0x19233a, 0xf5f5f5)
  static let muted = Studio.color(0x59667b, 0xcecece)
}
