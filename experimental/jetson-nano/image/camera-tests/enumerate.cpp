// SPDX-License-Identifier: MIT
// Non-capturing probe: a successful zero-device enumeration is valid.
#include <Argus/Argus.h>
#include <iostream>
#include <vector>

int main()
{
    Argus::Status status = Argus::STATUS_OK;
    Argus::UniqueObj<Argus::CameraProvider> provider(
        Argus::CameraProvider::create(&status));
    auto *iface = Argus::interface_cast<Argus::ICameraProvider>(provider);
    if (status != Argus::STATUS_OK || !iface) {
        std::cerr << "ARGUS_PROVIDER=FAIL status=" << status << "\n";
        return 1;
    }
    std::vector<Argus::CameraDevice *> devices;
    status = iface->getCameraDevices(&devices);
    if (status != Argus::STATUS_OK) {
        std::cerr << "ARGUS_ENUMERATION=FAIL status=" << status << "\n";
        return 1;
    }
    std::cout << "ARGUS_VERSION=" << iface->getVersion() << "\n";
    std::cout << "ARGUS_DEVICE_COUNT=" << devices.size() << "\n";
    std::cout << "ARGUS_ENUMERATION=PASS (no capture attempted)\n";
}
