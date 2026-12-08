// Header, native C++ ABI and dynamically linked library acceptance test.
#include <cuda_runtime.h>
#include <cublas_v2.h>
#include <cudnn.h>
#include <NvInfer.h>
#include <NvOnnxParser.h>
#include <cstdio>

class Logger : public nvinfer1::ILogger {
public:
    void log(Severity severity, const char *msg) noexcept override {
        if (severity <= Severity::kWARNING) std::fprintf(stderr, "%s\n", msg);
    }
};

int main() {
    int devices = 0;
    if (cudaGetDeviceCount(&devices) != cudaSuccess || devices < 1) return 1;
    cublasHandle_t blas = nullptr;
    if (cublasCreate(&blas) != CUBLAS_STATUS_SUCCESS) return 2;
    int blasVersion = 0;
    if (cublasGetVersion(blas, &blasVersion) != CUBLAS_STATUS_SUCCESS) return 3;
    if (cublasDestroy(blas) != CUBLAS_STATUS_SUCCESS) return 4;
    cudnnHandle_t dnn = nullptr;
    if (cudnnCreate(&dnn) != CUDNN_STATUS_SUCCESS) return 5;
    size_t dnnVersion = cudnnGetVersion();
    if (cudnnDestroy(dnn) != CUDNN_STATUS_SUCCESS) return 6;
    Logger logger;
    auto *runtime = nvinfer1::createInferRuntime(logger);
    auto *builder = nvinfer1::createInferBuilder(logger);
    if (!runtime || !builder) return 7;
    int dla = builder->getNbDLACores();
    auto *network = builder->createNetworkV2(1U << static_cast<unsigned>(
        nvinfer1::NetworkDefinitionCreationFlag::kEXPLICIT_BATCH));
    if (!network) return 8;
    auto *parser = nvonnxparser::createParser(*network, logger);
    if (!parser) return 9;
    delete parser;
    delete network;
    delete builder;
    delete runtime;
    std::printf("CUBLAS_VERSION=%d CUDNN_VERSION=%zu TENSORRT=%d.%d.%d DLA_CORES=%d\n",
      blasVersion, dnnVersion, NV_TENSORRT_MAJOR, NV_TENSORRT_MINOR, NV_TENSORRT_PATCH, dla);
    if (blasVersion != 11606 || dnnVersion != 8600 ||
        NV_TENSORRT_MAJOR != 8 || NV_TENSORRT_MINOR != 5 || dla != 0) return 10;
    std::puts("INFERENCE_DEVELOPMENT_CHECK=PASS");
    return 0;
}
