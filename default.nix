{ pkgs, nixpkgs }:

let
  xtoolPkgs = import nixpkgs {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.allowUnfree = true;
  };
  xtool = xtoolPkgs.callPackage ./xtool { };
  xtoolBuildHook = xtoolPkgs.xtoolBuildHook.override {
    inherit xtool;

    # TODO: drop once nixpkgs has xtool 2.0
    makeSetupHook =
      args: script:
      xtoolPkgs.makeSetupHook (args // { substitutions.xcode = xtoolPkgs.darwin.xcode_27_1; }) (
        xtoolPkgs.runCommand "hook.sh" { } "patch -o $out ${script} ${./xtool/build-hook.patch}"
      );

    swift = xtoolPkgs.swift.overrideAttrs (old: {
      # swift-build finds libclang through ToolchainInfo.plist
      buildCommand = old.buildCommand + ''
        cp ${./xtool/ToolchainInfo.plist} "$out/ToolchainInfo.plist"
      '';
    });
  };
in
{
  inherit
    xtoolPkgs
    xtool
    xtoolBuildHook
    ;

  androidSdk = args: import ./android-sdk.nix ({ inherit pkgs; } // args);

  capacitor = {
    buildAndroidApp = pkgs.callPackage ./capacitor/android.nix { };
    buildIosApp = import ./capacitor/ios.nix { inherit pkgs xtoolPkgs xtoolBuildHook; };
  };
}
