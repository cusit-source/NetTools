import Foundation

struct NetInterface: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let family: String
    let address: String
    let netmask: String?
}
