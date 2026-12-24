// Prints what this machine offers to Core ML, and whether this process may send key events or use Accessibility.
import ApplicationServices
import CoreML
import Metal

for d in MLComputeDevice.allComputeDevices {
    switch d {
    case .cpu: print("coreml device: CPU")
    case .gpu(let g): print("coreml device: GPU \(g.metalDevice.name)")
    case .neuralEngine(let n): print("coreml device: Neural Engine, \(n.totalCoreCount) cores")
    @unknown default: print("coreml device: unknown")
    }
}
print("metal default device: \(MTLCreateSystemDefaultDevice()?.name ?? "none")")
print("may post events (CGPreflightPostEventAccess): \(CGPreflightPostEventAccess())")
print("accessibility trusted (AXIsProcessTrusted): \(AXIsProcessTrusted())")
