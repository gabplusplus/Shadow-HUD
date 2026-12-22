// Building blocks of the settings, with Liquid Glass for the controls.
import SwiftUI

/// A glass button that can be the chosen one of several.
struct Choice<S: Shape, V: View>: View {
    let name: String, on: Bool, shape: S, color: Color, act: () -> Void; @ViewBuilder let label: () -> V
    init(_ name: String, _ on: Bool, _ shape: S, color: Color = .accentColor, _ act: @escaping () -> Void, @ViewBuilder _ label: @escaping () -> V) { self.name = name; self.on = on; self.shape = shape; self.color = color; self.act = act; self.label = label }
    var body: some View { Button(action: act) { label().contentShape(shape) }.buttonStyle(.plain).glassEffect(on ? .regular.tint(color).interactive() : .regular.interactive(), in: shape).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : []) }
}
/// Several short texts of which one is chosen.
struct Choices<T: Hashable>: View {
    let all: [(T, String)]; @Binding var pick: T
    var body: some View { GlassEffectContainer(spacing: 2) { HStack(spacing: 5) { ForEach(all, id: \.0) { v, name in Choice(name, pick == v, .capsule, { pick = v }) { Text(name).font(.system(size: 11, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity).frame(height: 22) } } } } }
}
struct Card<V: View>: View {
    @ViewBuilder let content: () -> V
    init(@ViewBuilder _ c: @escaping () -> V) { content = c }
    var body: some View { VStack(alignment: .leading, spacing: 10, content: content).padding(11).frame(maxWidth: .infinity, alignment: .leading).glassEffect(.regular, in: .rect(cornerRadius: 16)) }
}
struct Note: View { let s: String; init(_ s: String) { self.s = s }; var body: some View { Text(s).font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
struct Title: View { let s: String; init(_ s: String) { self.s = s }; var body: some View { Text(s).font(.system(size: 12, weight: .medium)) } }
struct GlassField: View {
    let name: String, hint: String; @Binding var text: String
    init(_ name: String, _ hint: String, _ text: Binding<String>) { self.name = name; self.hint = hint; _text = text }
    var body: some View { TextField(name, text: $text, prompt: Text(hint)).textFieldStyle(.plain).font(.system(size: 12)).padding(.horizontal, 10).frame(height: 24).glassEffect(.regular.interactive(), in: .capsule) }
}
/// A colored symbol, a title with a line below it, and a control.
struct Row<V: View>: View {
    let symbol: String, color: Color, title: String, text: String?; @ViewBuilder let control: () -> V
    init(_ symbol: String, _ color: Color, _ title: String, _ text: String?, @ViewBuilder control: @escaping () -> V) { self.symbol = symbol; self.color = color; self.title = title; self.text = text; self.control = control }
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).frame(width: 24, height: 24).background(color.gradient, in: .rect(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 1) { Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1); if let t = text { Text(t).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2) } }
            Spacer(minLength: 4); control()
        }
    }
}
