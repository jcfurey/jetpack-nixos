// SPDX-License-Identifier: MIT
#include <opencv2/core.hpp>
#include <opencv2/core/cuda.hpp>
#include <opencv2/cudaarithm.hpp>
#include <cstdio>
#include <cmath>

int main() {
    if (cv::cuda::getCudaEnabledDeviceCount() < 1) return 1;
    cv::cuda::setDevice(0);
    cv::cuda::DeviceInfo gpu(0);
    if (gpu.majorVersion() != 5 || gpu.minorVersion() != 3) return 2;
    std::printf("OPENCV=%s GPU=%s SM=%d.%d\n", CV_VERSION, gpu.name(),
                gpu.majorVersion(), gpu.minorVersion());
    const cv::Mat x = (cv::Mat_<float>(2, 2) << 1, 2, 3, 4);
    const cv::Mat y = (cv::Mat_<float>(2, 2) << 5, 6, 7, 8);
    cv::cuda::GpuMat dx, dy, dz;
    dx.upload(x); dy.upload(y);
    cv::cuda::add(dx, dy, dz);
    cv::Mat z;
    dz.download(z);
    if (cv::norm(z, x + y, cv::NORM_INF) != 0) return 3;
    std::puts("OPENCV_CUDA_ADD=PASS");
    cv::cuda::gemm(dx, dy, 1.0, cv::cuda::GpuMat(), 0.0, dz);
    dz.download(z);
    if (cv::norm(z, x * y, cv::NORM_INF) > 1e-5) return 4;
    std::puts("OPENCV_CUDA_GEMM=PASS");
    return 0;
}
