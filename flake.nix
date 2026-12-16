{
  description = "playolo — dev shell для сборки APK на NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config = {
          allowUnfree = true;
          android_sdk.accept_license = true;
        };
      };
      buildToolsVersion = "36.0.0";
      android = pkgs.androidenv.composeAndroidPackages {
        platformVersions = [ "34" "35" "36" ];
        buildToolsVersions = [ buildToolsVersion "35.0.0" ];
        includeNDK = true;
        ndkVersions = [ "28.2.13676358" ]; # = flutter.ndkVersion
        includeEmulator = false;
        includeSystemImages = false;
      };
      sdk = "${android.androidsdk}/libexec/android-sdk";
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        packages = [ pkgs.flutter pkgs.jdk17 android.androidsdk ];
        ANDROID_HOME = sdk;
        ANDROID_SDK_ROOT = sdk;
        JAVA_HOME = pkgs.jdk17.home;
        # Gradle скачивает aapt2 под обычный Linux — на NixOS он не запустится.
        GRADLE_OPTS = "-Dorg.gradle.project.android.aapt2FromMavenOverride=${sdk}/build-tools/${buildToolsVersion}/aapt2";
        shellHook = ''
          echo "flutter: $(flutter --version 2>/dev/null | head -1)"
          echo "Нужен Flutter >= 3.47. Сборка: flutter build apk --release"
        '';
      };
    };
}
