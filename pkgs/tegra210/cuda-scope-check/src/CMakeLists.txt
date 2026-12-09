cmake_minimum_required(VERSION 3.25)
project(nano_cuda_scope_check LANGUAGES CXX CUDA)
find_package(CUDAToolkit 11.4 REQUIRED)
add_executable(nano-cuda-scope-check check.cpp)
target_compile_features(nano-cuda-scope-check PRIVATE cxx_std_14)
target_link_libraries(nano-cuda-scope-check PRIVATE
  CUDA::cudart CUDA::cuda_driver CUDA::nvrtc CUDA::cublas CUDA::cufft
  CUDA::curand CUDA::cusolver CUDA::cusparse CUDA::nppial CUDA::nppc)
install(TARGETS nano-cuda-scope-check)
