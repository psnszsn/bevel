{
  description = "bevel: Blender-style widgets for siv";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Pinned to the day's master that is Zig 0.18.0-dev.1186+9dd2c8c88, which siv requires.
    zig-overlay = {
      url = "github:mitchellh/zig-overlay/6aad0084d405f9661050b305514ca1fe627b9919";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-compat.follows = "";
    };
  };

  outputs = { self, nixpkgs, zig-overlay }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system} system);
    in
    {
      devShells = forAll (pkgs: system:
        let
          # siv links these from the system and opens the Vulkan loader at
          # run time; `zig build` fetches and builds everything else.
          libs = with pkgs; [ wayland libxkbcommon fontconfig vulkan-loader ];
        in
        {
          default = pkgs.mkShell {
            # Zig 0.18.0-dev.1186+9dd2c8c88, matching build.zig.zon and siv's.
            packages = [ zig-overlay.packages.${system}.master pkgs.pkg-config pkgs.wayland-scanner ];
            buildInputs = libs ++ [ pkgs.vulkan-headers pkgs.wayland-protocols ];
            LD_LIBRARY_PATH = "${pkgs.lib.makeLibraryPath libs}:/run/opengl-driver/lib";
          };
        });
    };
}
