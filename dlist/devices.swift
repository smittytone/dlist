/*
    dlist
    dlist_extensions.swift

    Copyright © 2026 Tony Smith. All rights reserved.

    MIT License
    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sub-license, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NON-INFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
*/

import Foundation
import Clicore


extension Dlist {

    /**
     Get a list of possible devices from the `/dev` directory.
     At this point we don't parse the list: we just obtain it, but
     we only include those devices prefixed `cu.`.

     - Parameters:
        - from:             The Unix path at which to look for devices.
        - ignorableDevices: A slice of devices the user has told us to ignore.

     - Returns An array of the items in `/dev`.
     */
    static func getDevices(from devicesPath: String, _ ignorableDevices: ArraySlice<String>) -> [String] {

        var list: [String] = []
        var finalList: [String] = []

        // Get the files in the target directory
        do {
            list = try FileManager.default.contentsOfDirectory(atPath: devicesPath)
        } catch {
            Stdio.reportErrorAndExit("\(devicesPath) cannot be found", 2)
        }

#if os(macOS)
        // For macOS, we just look out for devices in `/dev` prefixed `cu.`,
        // and make sure we ignore macOS-added items, eg. `cu.Bluetooth-Incoming`.
        for device in list {
            if device.hasPrefix("cu.") && doKeepDevice(device, ignorableDevices) {
                finalList.append(device)
            }
        }
#elseif os(Linux)
        // We need a narrower focus for Linux: devices will be `/dev/ttyUSBx` or `/dev/ttyACMx`.
        // These are listed even if no device is connected, so we check `/sys/class/tty/ttyUSB*` and
        // `/sys/class/tty/ttyACM*` which only appear when devices *are* connected
        for device in list {
            if device.hasPrefix("ttyUSB") || device.hasPrefix("ttyACM") {
                finalList.append(device)
            }
        }
#endif

        return finalList
    }


    /**
     List any and all available connected MCUs.

     If only one is available, write its path to STDOUT for piping.

     If multiple are available, write their paths as a table to STDERR so the user
     can select one of them by calling `dlist` with its index as an argument.

     If a selected device is available, write is path to STDOUT for piping.

     If no devices are present, write a warning to STDERR.

     - Parameters:
        - deviceList:       A slice of known connected devices.
        - ignorableDevices: A slice of devices the user has told us to ignore.
        - settings:         A structure of settings values.
     */
    static func showDevices(_ deviceList: ArraySlice<String>, _ ignorableDevices: ArraySlice<String>, _ settings: Settings) {

        if deviceList.count > 0 {
            if deviceList.count == 1 && !settings.showData {
                // Warn if a device has been specified anyway
                if settings.targetDevice != -1 && settings.targetDevice != 1 {
                    Stdio.reportWarning("\(settings.targetDevice) is out of range (1)")
                }

                // Write the path of the only device to STDOUT
                Stdio.output(settings.DEV_DIR_PATH + deviceList[0])
            } else {
                // Check any specified index is valid
                // NOTE Presented list initial index is 1
                var useDevice = settings.targetDevice
                if useDevice > deviceList.count {
                    Stdio.reportWarning("\(settings.targetDevice) is out of range (1-\(deviceList.count))")
                    useDevice = -1
                }

                // Write the path of the valid chosen device to STDOUT
                if useDevice != -1 && !settings.showData {
                    Stdio.output(settings.DEV_DIR_PATH + deviceList[useDevice - 1])
                    return
                }

                // List devices to STDERR (ie. for humans)
#if os(macOS)
                var deviceData: [String: SerialDeviceInfo] = [:]
                if !settings.inTest {
                    deviceData = findConnectedSerialDevices(ignorableDevices)
                    if deviceData.isEmpty {
                        Stdio.reportError("Unable to read connected devices")
                        return
                    }
                }
#endif
                // FROM 0.5.1
                // Correctly list one item when specified
                var showDeviceList = deviceList
                if useDevice != -1 {
                    showDeviceList = [deviceList[useDevice - 1]]
                }

                // FROM 0.2.5
                // Tabulate info output
                var rows: [[String]] = [[" ", "Device Path", "Device Type", "Vendor"]]
                var widths = [rows[0][0].count, rows[0][1].count, rows[0][2].count, rows[0][3].count]
                var count = useDevice != -1 ? useDevice : 1
                for device in showDeviceList {
                    let deviceNumber = String(format: "%d", count)
                    let devicePath = settings.DEV_DIR_PATH + device
#if os(macOS)
                    let sd = deviceData[devicePath] ?? SerialDeviceInfo()
#else
                    let deviceSysPath = settings.SYS_PATH_LINUX.hasSuffix("/")
                        ? settings.SYS_PATH_LINUX + device
                        : settings.SYS_PATH_LINUX + "/" + device
                    let sd = getDeviceInfo(deviceSysPath)
#endif
                    rows.append([deviceNumber, devicePath, sd.productType, sd.vendorName])

                    if widths[0] < deviceNumber.count   { widths[0] = deviceNumber.count }
                    if widths[1] < devicePath.count     { widths[1] = devicePath.count }
                    if widths[2] < sd.productType.count { widths[2] = sd.productType.count }
                    if widths[3] < sd.vendorName.count  { widths[3] = sd.vendorName.count }

                    count += 1
                }

                // Print the top of the table
                Stdio.report("┌─" + String(repeating: "─", count: widths[0]) + "─┬─" + String(repeating: "─", count: widths[1]) + "─┬─" + String(repeating: "─", count: widths[2]) + "─┬─" + String(repeating: "─", count: widths[3]) + "─┐")

                // Print the rows
                for row in rows {
                    Stdio.report("│ " + row[0] + String(repeating: " ", count: widths[0] - row[0].count) + " │ " + row[1] + String(repeating: " ", count: widths[1] - row[1].count) + " │ " + row[2] + String(repeating: " ", count: widths[2] - row[2].count) + " │ " + row[3] + String(repeating: " ", count: widths[3] - row[3].count) + " │")

                    if row != rows.last {
                        Stdio.report("├─" + String(repeating: "─", count: widths[0]) + "─┼─" + String(repeating: "─", count: widths[1]) + "─┼─" + String(repeating: "─", count: widths[2]) + "─┼─" + String(repeating: "─", count: widths[3]) + "─┤")
                    }
                }

                // Print the bottom of the table
                Stdio.report("└─" + String(repeating: "─", count: widths[0]) + "─┴─" + String(repeating: "─", count: widths[1]) + "─┴─" + String(repeating: "─", count: widths[2]) + "─┴─" + String(repeating: "─", count: widths[3]) + "─┘")
            }
        } else {
            if settings.silenceNoDevicesWarning {
                return
            }
#if os(macOS)
            Stdio.report(withEmoji: "🚫", "No connected devices")
#else
            Stdio.report("No connected devices")
#endif
        }
    }

}
