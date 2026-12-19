import Configuration
import Foundation
import SimPackageKit

@main
struct Example {
    static func main() {
        let config = ConfigReader(provider: EnvironmentVariablesProvider())

        guard let path = config.string(forKey: "ts2.path") else {
            print("TS2_PATH is not set. Point it at The Sims 2 folder that holds the .package files.")
            exit(1)
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            print("TS2_PATH points at \(path), which is not a folder.")
            exit(1)
        }

        print("The Sims 2 is installed at \(path).")
    }
}
