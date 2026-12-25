import Combine
import SwiftUI

/// View-local state, used in place of SwiftUI's `@State`. In recent SDKs `@State` is a macro whose
/// compiler plugin comes only with full Xcode, so code that uses it does not build with the free
/// command line tools. Do not use `@State`, `#Preview` or `@Observable` in this project.
@propertyWrapper struct Local<Value>: DynamicProperty {
    final class Box: ObservableObject {
        @Published var value: Value
        init(_ value: Value) { self.value = value }
    }
    @StateObject private var box: Box

    init(wrappedValue: Value) { _box = StateObject(wrappedValue: Box(wrappedValue)) }

    @MainActor var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }
    @MainActor var projectedValue: Binding<Value> { $box.value }
}
