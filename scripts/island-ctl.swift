// Usage: swift scripts/island-ctl.swift expand|collapse
import Foundation
let cmd = CommandLine.arguments.dropFirst().first ?? "expand"
DistributedNotificationCenter.default().postNotificationName(.init("com.markveltre.ClaudeIsland.\(cmd)"), object: nil, userInfo: nil, deliverImmediately: true)
