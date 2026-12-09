// SPDX-License-Identifier: MIT
#include <onnxruntime_cxx_api.h>
#include <array>
#include <cstdio>
#include <cmath>

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    Ort::Env env(ORT_LOGGING_LEVEL_WARNING, "numeric-check");
    Ort::SessionOptions options;
    options.SetIntraOpNumThreads(1);
    options.SetGraphOptimizationLevel(ORT_DISABLE_ALL);
    options.EnableProfiling("numeric");
    OrtCUDAProviderOptions cuda{};
    cuda.device_id = 0;
    cuda.gpu_mem_limit = 128 * 1024 * 1024;
    cuda.do_copy_in_default_stream = 1;
    options.AppendExecutionProvider_CUDA(cuda);
    Ort::Session session(env, argv[1], options);
    const std::array<int64_t, 1> shape{4};
    std::array<float, 4> x{1,2,3,4}, y{5,6,7,8};
    auto mem = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    std::array<Ort::Value, 2> inputs{
        Ort::Value::CreateTensor<float>(mem, x.data(), x.size(), shape.data(), shape.size()),
        Ort::Value::CreateTensor<float>(mem, y.data(), y.size(), shape.data(), shape.size())
    };
    const char *names[] = {"x","y"}, *outnames[] = {"z"};
    auto outputs = session.Run(Ort::RunOptions{nullptr}, names, inputs.data(), inputs.size(), outnames, 1);
    if (outputs[0].GetTensorTypeAndShapeInfo().GetElementCount() != x.size()) return 2;
    auto *z = outputs[0].GetTensorMutableData<float>();
    for (size_t i = 0; i < x.size(); ++i)
        if (std::fabs(z[i] - (x[i] + y[i])) > 1e-6f) return 3;
    Ort::AllocatorWithDefaultOptions alloc;
    auto profile = session.EndProfilingAllocated(alloc);
    std::printf("PROFILE=%s\n", profile.get());
    std::puts("ONNX_ARITHMETIC=PASS");
}
