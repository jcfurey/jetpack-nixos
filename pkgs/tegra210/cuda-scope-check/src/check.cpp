// SPDX-License-Identifier: MIT
#include <cuda.h>
#include <cuda_runtime.h>
#include <nvrtc.h>
#include <cublas_v2.h>
#include <cufft.h>
#include <curand.h>
#include <cusolverDn.h>
#include <cusparse.h>
#include <npp.h>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>

#define CHECK(expr) do { if (!(expr)) { \
    std::fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #expr); std::exit(1); \
} } while (0)
#define OK(expr) CHECK((expr) == 0)

template<typename T> T *device(const T *values, size_t n) {
    T *p = nullptr;
    OK(cudaMalloc(&p, n * sizeof(T)));
    if (values) OK(cudaMemcpy(p, values, n * sizeof(T), cudaMemcpyHostToDevice));
    return p;
}
template<typename T> std::vector<T> read(T *p, size_t n) {
    std::vector<T> values(n);
    OK(cudaMemcpy(values.data(), p, n * sizeof(T), cudaMemcpyDeviceToHost));
    return values;
}
static void near(float actual, float expected) {
    CHECK(std::isfinite(actual) && std::fabs(actual - expected) < 1e-4f);
}
static void pass(const char *name) {
    std::printf("%s=PASS\n", name);
    std::fflush(stdout);
}

int main() {
    int runtime = 0, driver = 0;
    cudaDeviceProp prop{};
    OK(cudaGetDeviceProperties(&prop, 0));
    OK(cudaRuntimeGetVersion(&runtime));
    OK(cudaDriverGetVersion(&driver));
    CHECK(prop.major == 5 && prop.minor == 3 && runtime == 11040 && driver == 11040);
    std::printf("GPU=%s SM=%d.%d runtime=%d driver=%d\n", prop.name, prop.major, prop.minor, runtime, driver);

    const float x[] = {1, 2, 3, 4}, y[] = {10, 20, 30, 40};
    float *dx = device(x, 4), *dy = device(y, 4);
    cublasHandle_t blas;
    OK(cublasCreate(&blas));
    const float alpha = 2;
    OK(cublasSaxpy(blas, 4, &alpha, dx, 1, dy, 1));
    auto result = read(dy, 4);
    for (int i = 0; i < 4; ++i) near(result[i], y[i] + alpha * x[i]);
    OK(cublasDestroy(blas));
    pass("CUBLAS_SAXPY");

    cufftComplex impulse[] = {{1,0}, {0,0}, {0,0}, {0,0}};
    auto *fftData = device(impulse, 4);
    cufftHandle plan;
    OK(cufftPlan1d(&plan, 4, CUFFT_C2C, 1));
    OK(cufftExecC2C(plan, fftData, fftData, CUFFT_FORWARD));
    for (auto v : read(fftData, 4)) { near(v.x, 1); near(v.y, 0); }
    OK(cufftDestroy(plan)); OK(cudaFree(fftData));
    pass("CUFFT_IMPULSE");

    float *rngData = device<float>(nullptr, 16);
    curandGenerator_t rng;
    OK(curandCreateGenerator(&rng, CURAND_RNG_PSEUDO_DEFAULT));
    OK(curandSetPseudoRandomGeneratorSeed(rng, 1234));
    OK(curandGenerateUniform(rng, rngData, 16));
    auto samples = read(rngData, 16);
    for (float v : samples) CHECK(std::isfinite(v) && v > 0 && v <= 1);
    CHECK(samples.front() != samples.back());
    OK(curandDestroyGenerator(rng)); OK(cudaFree(rngData));
    pass("CURAND_UNIFORM");

    // Solve a diagonal symmetric positive-definite matrix by Cholesky.
    const float matrix[] = {4,0,0,9};
    float *a = device(matrix, 4);
    int *info = device<int>(nullptr, 1), lwork = 0;
    cusolverDnHandle_t solver;
    OK(cusolverDnCreate(&solver));
    OK(cusolverDnSpotrf_bufferSize(solver, CUBLAS_FILL_MODE_LOWER, 2, a, 2, &lwork));
    CHECK(lwork > 0);
    float *work = device<float>(nullptr, lwork);
    OK(cusolverDnSpotrf(solver, CUBLAS_FILL_MODE_LOWER, 2, a, 2, work, lwork, info));
    CHECK(read(info, 1)[0] == 0);
    result = read(a, 4); near(result[0], 2); near(result[3], 3);
    OK(cudaFree(work)); OK(cudaFree(info)); OK(cudaFree(a)); OK(cusolverDnDestroy(solver));
    pass("CUSOLVER_CHOLESKY");

    // Sparse diagonal matrix times a vector: [2, 3] * [1, 2].
    const int rows[] = {0,1,2}, cols[] = {0,1};
    const float vals[] = {2,3};
    int *dr = device(rows, 3), *dc = device(cols, 2);
    float *dv = device(vals, 2);
    cusparseHandle_t sparse;
    cusparseSpMatDescr_t mat;
    cusparseDnVecDescr_t vx, vy;
    OK(cusparseCreate(&sparse));
    OK(cusparseCreateCsr(&mat, 2, 2, 2, dr, dc, dv,
        CUSPARSE_INDEX_32I, CUSPARSE_INDEX_32I, CUSPARSE_INDEX_BASE_ZERO, CUDA_R_32F));
    OK(cusparseCreateDnVec(&vx, 2, dx, CUDA_R_32F));
    OK(cusparseCreateDnVec(&vy, 2, dy, CUDA_R_32F));
    const float one = 1, zero = 0;
    size_t bufferSize = 0;
    OK(cusparseSpMV_bufferSize(sparse, CUSPARSE_OPERATION_NON_TRANSPOSE, &one, mat, vx,
        &zero, vy, CUDA_R_32F, CUSPARSE_MV_ALG_DEFAULT, &bufferSize));
    void *buffer = nullptr;
    if (bufferSize) OK(cudaMalloc(&buffer, bufferSize));
    OK(cusparseSpMV(sparse, CUSPARSE_OPERATION_NON_TRANSPOSE, &one, mat, vx,
        &zero, vy, CUDA_R_32F, CUSPARSE_MV_ALG_DEFAULT, buffer));
    result = read(dy, 2); near(result[0], 2); near(result[1], 6);
    if (buffer) OK(cudaFree(buffer));
    OK(cusparseDestroyDnVec(vx)); OK(cusparseDestroyDnVec(vy));
    OK(cusparseDestroySpMat(mat)); OK(cusparseDestroy(sparse));
    OK(cudaFree(dr)); OK(cudaFree(dc)); OK(cudaFree(dv));
    pass("CUSPARSE_SPMV");

    NppiSize roi{4, 1};
    OK(nppiAddC_32f_C1R(dx, 4 * sizeof(float), 2.0f, dy, 4 * sizeof(float), roi));
    result = read(dy, 4);
    for (int i = 0; i < 4; ++i) near(result[i], x[i] + 2);
    pass("NPP_ADD_CONSTANT");

    // Compile a tiny numeric kernel with the split NVRTC component, then
    // run it through the actual installed Tegra CUDA driver.
    nvrtcProgram program;
    const char *src = "extern \"C\" __global__ void twice(float *p) { p[threadIdx.x] *= 2; }";
    OK(nvrtcCreateProgram(&program, src, "twice.cu", 0, nullptr, nullptr));
    const char *opts[] = {"--gpu-architecture=compute_53"};
    nvrtcResult compile = nvrtcCompileProgram(program, 1, opts);
    if (compile != NVRTC_SUCCESS) {
        size_t n = 0; nvrtcGetProgramLogSize(program, &n);
        std::vector<char> log(n); nvrtcGetProgramLog(program, log.data());
        std::fprintf(stderr, "%s\n", log.data());
    }
    CHECK(compile == NVRTC_SUCCESS);
    size_t n = 0; OK(nvrtcGetPTXSize(program, &n));
    std::vector<char> ptx(n); OK(nvrtcGetPTX(program, ptx.data()));
    OK(nvrtcDestroyProgram(&program));
    CUmodule module; CUfunction func;
    OK(cuInit(0)); OK(cuModuleLoadData(&module, ptx.data()));
    OK(cuModuleGetFunction(&func, module, "twice"));
    CUdeviceptr ptr = reinterpret_cast<CUdeviceptr>(dx);
    void *args[] = {&ptr};
    OK(cuLaunchKernel(func, 1,1,1, 4,1,1, 0, nullptr, args, nullptr));
    result = read(dx, 4);
    for (int i = 0; i < 4; ++i) near(result[i], x[i] * 2);
    OK(cuModuleUnload(module));
    pass("NVRTC_PTX_DRIVER");
    OK(cudaFree(dx)); OK(cudaFree(dy));
    pass("NANO_CUDA_SCOPE");
}
