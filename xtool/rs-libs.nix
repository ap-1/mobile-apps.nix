{
  rustPlatform,
  fetchFromGitHub,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "xtool-rs-libs";
  version = "0.3.0";

  src = fetchFromGitHub {
    owner = "xtool-org";
    repo = "xtool-rs-libs";
    tag = "v${finalAttrs.version}";
    hash = "sha256-ErGNdu6oDaHtPJ7q4y1PHuvNjklQfbru9QkHooYr+F4=";
  };

  cargoHash = "sha256-0+c/Zr+SpTLl9xCYpWYX1i4rXbt8Fu9b9hiMQNrDtXc=";

  postInstall = ''
    install -Dm644 -t "$out/include" include/*.h
    mkdir -p "$out/lib/pkgconfig"
    cat > "$out/lib/pkgconfig/xtool_rs.pc" <<EOF
    Name: xtool_rs
    Description: C bindings to the Rust libraries used by xtool
    Version: ${finalAttrs.version}
    Cflags: -I$out/include
    Libs: -L$out/lib -lxtool_rs
    EOF
  '';
})
