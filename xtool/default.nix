{
  lib,
  stdenv,
  callPackage,
  fetchFromGitHub,
  fetchpatch,
  fetchSwiftPMDeps,
  gitMinimal,
  linkFarm,
  llvmPackages,
  ncurses,
  sqlite,
  swiftPackages,
  swiftpm,
  xtool,
}:

let
  rs-libs = callPackage ./rs-libs.nix { };

  lld = llvmPackages.lld.overrideAttrs (old: {
    patches = old.patches ++ [
      # swift-build links packages with -r, which ld64.lld doesn't support
      (fetchpatch {
        url = "https://github.com/xtool-org/llvm-project/commit/9d5585fbf052899dfc35183b6872af546af523e3.patch";
        relative = "lld";
        hash = "sha256-i4GNHkPryVlOb+JOusb2w/IFxKbuF0mbtDeXr+YjVNQ=";
      })
    ];
  });

  toolset = linkFarm "xtool-toolset" {
    "bin/ld64.lld" = lib.getExe' lld "ld64.lld";
    # swift-build skips its Apple version check for llvm-lib
    "bin/llvm-lib" = lib.getExe' llvmPackages.llvm "llvm-libtool-darwin";
    "bin/llvm-objcopy" = lib.getExe' llvmPackages.llvm "llvm-objcopy";
    "bin/lipo" = lib.getExe' llvmPackages.llvm "llvm-lipo";
    "bin/dsymutil" = lib.getExe' llvmPackages.llvm "dsymutil";
  };

  replaceImpurePaths =
    lib.findFirst (patch: lib.hasSuffix "-replace-impure-paths.patch" (toString patch))
      (throw "nixpkgs' swift-build has no replace-impure-paths patch")
      swiftPackages.swift-build.patches;
in
xtool.overrideAttrs (
  finalAttrs: old: {
    version = "2.0.0-beta.6-unstable-2026-12-28";

    src = fetchFromGitHub {
      owner = "xtool-org";
      repo = "xtool";
      rev = "12e0a97440342413a313bb063f09daafbd1545d2";
      hash = "sha256-XRYJclig/NxEUI1FZhAtfBdA6DUq+HMFH2llomSYv+g=";
    };

    patches = [
      # TODO: drop once xtool depends on xtool-rs-libs 0.3.0 and AssetKit 1.3.0
      ./xtool-rs-libs.patch
      # TODO: https://github.com/xtool-org/xtool/pull/573
      ./source-packages-path.patch
    ];

    postPatch = ''
      rm Packages
      mkdir Packages
      ln -s "$swiftpmDeps"/Packages/* Packages/
      rm Packages/swift-build
      cp -r --no-preserve=mode "$swiftpmDeps/Packages/swift-build" Packages/
      patch -d Packages/swift-build -p1 < ${replaceImpurePaths}

      rm Packages/swift-package-manager
      cp -r --no-preserve=mode "$swiftpmDeps/Packages/swift-package-manager" Packages/
      cat ${lib.concatMapStringsSep " " (patch: "${patch}") swiftpm.patches} \
        | patch -d Packages/swift-package-manager -p1
      substituteInPlace Packages/swift-package-manager/Sources/PackageModel/UserToolchain.swift \
        --replace-fail '@out@' ${swiftpm}

      # tests run without PATH, and expect llvm-ar next to swift
      sed -i '0,/variables: \[:\]/s||variables: ["PATH": "${lib.makeBinPath [ llvmPackages.llvm ]}"]|' \
        Sources/XUtils/ProcessEnvironment.swift
      # only passes in debug builds
      substituteInPlace Tests/XToolTests/ComponentTests.swift --replace-fail \
        '@Test func noDarwinToolchainIsBundledWithDevBuilds' \
        '@Test(.disabled()) func noDarwinToolchainIsBundledWithDevBuilds'
    ''
    + lib.optionalString stdenv.hostPlatform.isDarwin ''
      # nixpkgs uses swift-corelibs-xctest on Darwin, which has no XCTExpectFailure
      rm Packages/swift-issue-reporting
      cp -r --no-preserve=mode "$swiftpmDeps/Packages/swift-issue-reporting" Packages/
      substituteInPlace Packages/swift-issue-reporting/Sources/IssueReportingTestSupport/XCTest.swift \
        --replace-fail '#if _runtime(_ObjC)' '#if false'
    '';

    swiftpmDeps = fetchSwiftPMDeps {
      inherit (finalAttrs)
        pname
        version
        src
        patches
        ;
      hash = "sha256-enqzGrOckUuPZaWUGcIAQ37hkD+sRw3yKfp8pNT7XUQ=";
    };

    buildInputs = old.buildInputs ++ [
      ncurses
      sqlite
      rs-libs
    ];

    nativeCheckInputs = [ gitMinimal ];

    # libgcc's unwinder crashes when swift-testing backtraces errors thrown from async code
    preCheck = ''
      export SWT_SWIFT_ERROR_BACKTRACING_ENABLED=0
    ''
    + lib.optionalString stdenv.hostPlatform.isDarwin ''
      # xtool defaults to ~/Library/Caches, and $HOME is /var/empty in the sandbox
      export XTL_TMPDIR="$TMPDIR"
    '';

    # SwiftBuild loads its specs from these bundles next to the executable
    postInstall = ''
      cp -r "$(swiftpmBinPath)"/*.bundle "$out/bin/"
    ''
    + old.postInstall
    + lib.optionalString stdenv.hostPlatform.isLinux ''
      XTL_TOOLSET_TARBALL=${toolset} "$out/bin/xtool" darwin-toolchain export \
        "$out/bin/xtool_XToolSupport.bundle/darwin-toolchain"
    '';

    makeWrapperArgs =
      old.makeWrapperArgs
      ++ lib.optionals stdenv.hostPlatform.isLinux [
        # SwiftPM needs llvm-ar
        "--suffix"
        "PATH"
        ":"
        (lib.makeBinPath [ llvmPackages.llvm ])
        # builds only see /usr/bin and /bin by default
        "--run"
        ''export XTL_ENV_PATH="''${XTL_ENV_PATH-$PATH}"''
      ];
  }
)
