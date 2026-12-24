// The few names iphone-touch uses of Xcode's own CoreDevice framework, which comes without a
// Swift interface: compiled for its module only. At run time the real one is loaded.
import Foundation

public struct Capability {}
public protocol DeviceCapabilityProtocol {}
public protocol DeviceCapability {
    associatedtype ProtocolType
    associatedtype ImplType
    static var capability: Capability { get }
}
public struct CapabilityStaticMember<A> {}
public struct HIDDeviceCapability: DeviceCapability {
    public typealias ProtocolType = Any
    public typealias ImplType = Any
    public static var capability: Capability { fatalError() }
}
public struct DigitizerHIDCapability: DeviceCapability {
    public typealias ProtocolType = any HIDDigitizer
    public typealias ImplType = Any
    public static var capability: Capability { fatalError() }
}
extension CapabilityStaticMember where A == HIDDeviceCapability {
    public static var digitizer: CapabilityStaticMember<DigitizerHIDCapability> { fatalError() }
}
public struct DigitizerPoint {
    public init(x: Double, y: Double) { fatalError() }
}
public enum DigitizerEventType { case start, position, end }
public enum DigitizerEdge { case none, left, top, bottom, right }
public enum DigitizerTarget { case mainScreen, display1 }
public protocol HIDDigitizer: DeviceCapabilityProtocol {
    func send(pointOne: DigitizerPoint, pointTwo: DigitizerPoint?, eventType: DigitizerEventType, edge: DigitizerEdge, target: DigitizerTarget) throws
    func sendBarrier()
}
public class Device {
    init() {}
    final public func supports<A: DeviceCapability>(_ c: CapabilityStaticMember<A>) -> Bool { fatalError() }
    final public func getImplementation<A: DeviceCapability>(for c: CapabilityStaticMember<A>) async throws -> A.ProtocolType { fatalError() }
}
public class RemoteDevice {
    init() {}
    final public var device: Device { fatalError() }
    final public var id: UUID { fatalError() }
}
public class DeviceManager {
    init() {}
    public static var shared: DeviceManager { fatalError() }
    final public func allDevices() -> [RemoteDevice] { fatalError() }
}
