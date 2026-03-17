import Foundation

/// Formats a reward value as a euro amount with no decimal places. Example: €23
func formatReward(_ value: Double) -> String {
    String(format: "€%.0f", value)
}
