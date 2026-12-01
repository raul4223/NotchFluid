import SwiftUI
// Desvio: o SDK declara `State` também como macro (plugin SwiftUIMacros só existe no Xcode).
// Esse alias força o uso do property wrapper `State<Value>` sem o macro.
typealias LState<Value> = SwiftUICore.State<Value>
