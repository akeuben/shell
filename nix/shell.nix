{pkgs, default, ...}: pkgs.mkShell {
    inputsFrom = [
        default
    ];
}
