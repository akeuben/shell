{
    inputs = {
        nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
        astal = {
            url = "github:aylur/astal";
            inputs.nixpkgs.follows = "nixpkgs";
        };
    };

    outputs = { self, nixpkgs, astal }: let
        system = "x86_64-linux";
        pkgs = nixpkgs.legacyPackages.${system};
    in {
        packages.${system}.default = import ./nix/default.nix {
            inherit pkgs astal system;
        };

        devShells.${system}.default = import ./nix/shell.nix {
            inherit pkgs astal system;
            default = self.packages.${system}.default;
        };
    };
}
