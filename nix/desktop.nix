{pkgs, astal, system}: pkgs.stdenv.mkDerivation { 
    pname = "kappashell-desktop";
    version = "0.1.0";
    src = ../.;

    nativeBuildInputs = with pkgs; [
        meson
        ninja
        pkg-config
        vala
        gobject-introspection
        cmake
        libyaml
        wrapGAppsHook4
        wayland-scanner
    ] ++ [
        (import ./wl-vapi-gen.nix {inherit pkgs;})
    ]; 

    buildInputs = let 
        astalDeps = with astal.packages.${system}; [
            astal4
            apps
            io
            battery
            greet
            wireplumber 
            network 
            mpris 
            powerprofiles 
            tray 
            bluetooth
            hyprland
            wl
        ];
        deps = with pkgs; [
            libadwaita
            networkmanager
            json-glib
            libgee
            adwaita-icon-theme
            librsvg
            wayland
        ];
    in 
        astalDeps ++ deps;
}
