{ ... }: {
  imports = [
    ./pgadmin.nix
    ./typst.nix
    ./doctl.nix
    ./vlc.nix
    ./calibre-kindle.nix
    ./nix-du.nix
    ./local-llm.nix
  ];
}
