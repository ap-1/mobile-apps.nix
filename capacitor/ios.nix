{
  pkgs,
  xtoolPkgs,
  xtoolBuildHook,
}:

{
  src,
  pname,
  version,
  app,
  web,
  nodeModules,
  swiftpmDepsHash,
}:

let
  capacitor = pkgs.callPackage ./. { } {
    inherit app web nodeModules;
    platform = "ios";
  };
  project = "${app}/ios/App";
  resolved = "App.xcodeproj/project.xcworkspace/xcshareddata/swiftpm";
in
xtoolPkgs.stdenv.mkDerivation (finalAttrs: {
  inherit pname version src;

  postUnpack = ''
    (
      cd "$sourceRoot"
      ${capacitor.prepare}
    )
    sourceRoot="$sourceRoot/${project}"
  '';

  # fetchSwiftPMDeps usually goes in swiftpmDeps, which swiftpmUnpackHook unpacks into sourceRoot,
  # but here sourceRoot is an Xcode project with no Package.swift
  projectSwiftpmDeps = xtoolPkgs.fetchSwiftPMDeps {
    inherit (finalAttrs) pname version src;
    postUnpack = ''sourceRoot="$sourceRoot/${project}/${resolved}"'';
    hash = swiftpmDepsHash;
  };

  nativeBuildInputs = capacitor.nativeBuildInputs ++ [
    xtoolBuildHook
    xtoolPkgs.swiftpm
  ];
  inherit (capacitor) buildInputs;

  preBuild = ''
    mkdir SourcePackages
    # swiftpmUnpackDeps writes to .build, but xtool reads the directory itself
    ln -s . SourcePackages/.build
    # swiftpmUnpackDeps finds local packages through a manifest
    cat > SourcePackages/Package.swift <<EOF
    // swift-tools-version: 5.9
    import PackageDescription
    let package = Package(name: "App", dependencies: [.package(path: "$PWD/CapApp-SPM")])
    EOF
    swiftpmDeps=$projectSwiftpmDeps sourceRoot="$sourceRoot/SourcePackages" swiftpmUnpackDeps
  '';

  xtoolBuildFlags = [
    "--source-packages-path"
    "SourcePackages"
    # skips signing
    "--triple"
    "arm64-apple-ios-simulator"
  ];
})
