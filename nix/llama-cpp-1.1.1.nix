# llama.cppだけを1.1.1（b12977）へ上げる上書き。
#
# なぜ: Qwen4の対応（ggml-org/llama.cpp#33626、b12969以降）が要るが、flake.lockの
# nixpkgs-unstableのllama-cppは0.6.0（b11429）のまま。ほかの包みは上げたくないので、
# flake.lockは動かさず、unstableのllama-cppのレシピだけをnixpkgs masterの1.1.1に合わせる。
#
# 固定するもの: タグv1.1.1（commit 1579b02）のソースとnpm依存のハッシュ、ビルド番号12977。
# CUDA版（home/linux.nixの `.override { cudaSupport = true; }`）ではnvml.hの入った
# cuda_nvml_devも足す（1.1.1のCUDAバックエンドが使う）。
#
# いつ消すか: flake.lockの更新でunstableのllama-cppが1.1.1以上になれば、flake.nixの
# 条件（lib.versionOlder）で使われなくなる。そうなったらこのファイルとflake.nixの呼び出しを消す。
{
  lib,
  fetchFromGitHub,
  cudaPackages,
  llama-cpp,
}:

let
  buildNumber = "12977";
  buildCommit = "1579b02";

  isBuildInfoFlag =
    flag: lib.hasPrefix "-DLLAMA_BUILD_NUMBER:" flag || lib.hasPrefix "-DLLAMA_BUILD_COMMIT:" flag;
in
llama-cpp.overrideAttrs (
  finalAttrs: prev:
  let
    # `.override { cudaSupport = true; }` を後からかけても、この上書きはかけ直される。
    # cudaSupportは引数なので、元のレシピが作ったcmakeFlagsで見分ける。
    cudaSupport = lib.elem "-DGGML_CUDA:BOOL=TRUE" prev.cmakeFlags;
  in
  {
    version = "1.1.1";

    # 元のsrcはハッシュが0.6.0のものなので、置き換える。
    src = fetchFromGitHub {
      owner = "ggml-org";
      repo = "llama.cpp";
      tag = "v${finalAttrs.version}";
      hash = "sha256-TbaztJwADE4M3BsdAQ/tz44UuzHWDRU6uWZWInzjgLw=";
    };

    # 0.6.0で当てていたパッチは1.1.1に取り込まれている。
    patches = [ ];

    # npmDepsはfinalAttrsのsrc・patches・npmRoot・npmDepsHashを読むので、ここを変えれば付いてくる。
    npmRoot = "ui/apps/chat";
    npmDepsHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";

    # ビルド番号は元のレシピに埋め込まれている（llama-server --version・Web UIに出る）。
    preConfigure = ''
      pushd ${finalAttrs.npmRoot}
      LLAMA_BUILD_NUMBER=${buildNumber} npm run build
      popd
    '';

    cmakeFlags = lib.filter (flag: !isBuildInfoFlag flag) prev.cmakeFlags ++ [
      (lib.cmakeFeature "LLAMA_BUILD_NUMBER" buildNumber)
      (lib.cmakeFeature "LLAMA_BUILD_COMMIT" buildCommit)
    ];

    buildInputs = prev.buildInputs ++ lib.optionals cudaSupport [ cudaPackages.cuda_nvml_dev ];

    # nixpkgs masterの1.1.1と同じ（SYCLの分は除く）。
    disabledTests = [
      # Network needed.
      "test-tokenizers-ggml-vocabs"
      "test-download-model"
      "test-arg-parser"
      "test-thread-safety"
      "test-llama-context-model"
      # Tests convert_hf_to_gguf, which is not installed, and needs torch.
      "test-conversion-fp8"
      "test-kv-cache-scales"
      "test-mtmd-impl"
    ];
  }
)
