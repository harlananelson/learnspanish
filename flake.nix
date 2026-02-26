{
  description = "Spanish teaching system with adaptive learning and voice analysis";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      python = pkgs.python312;
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        name = "learnspanish";

        packages = [
          # R ecosystem
          pkgs.R
          pkgs.rPackages.shiny
          pkgs.rPackages.rhino
          pkgs.rPackages.bslib
          pkgs.rPackages.ggplot2
          pkgs.rPackages.dplyr
          pkgs.rPackages.tidyr
          pkgs.rPackages.purrr
          pkgs.rPackages.stringr
          pkgs.rPackages.glue
          pkgs.rPackages.htmltools
          pkgs.rPackages.igraph
          pkgs.rPackages.tidygraph
          pkgs.rPackages.ggraph
          pkgs.rPackages.arrow
          pkgs.rPackages.reticulate
          pkgs.rPackages.yaml
          pkgs.rPackages.jsonlite
          pkgs.rPackages.gt
          pkgs.rPackages.cli
          pkgs.rPackages.config
          pkgs.rPackages.sass
          pkgs.rPackages.httpuv
          pkgs.rPackages.later
          pkgs.rPackages.promises

          # Testing
          pkgs.rPackages.shinytest2
          pkgs.rPackages.chromote
          pkgs.rPackages.testthat
          pkgs.chromium

          # Python ecosystem
          python
          pkgs.uv

          # Audio processing system dependencies
          pkgs.ffmpeg
          pkgs.portaudio
          pkgs.libsndfile

          # SSL for LAN HTTPS
          pkgs.openssl

          # General tools
          pkgs.git
          pkgs.curl
          pkgs.jq
        ];

        LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath [
          pkgs.stdenv.cc.cc.lib
          pkgs.portaudio
          pkgs.libsndfile
        ];

        shellHook = ''
          # Create a clean directory with just NVIDIA driver stubs for PyTorch CUDA
          # This avoids polluting LD_LIBRARY_PATH with system glibc
          CUDA_STUB_DIR="$PWD/.cuda-stubs"
          if [ ! -d "$CUDA_STUB_DIR" ]; then
            mkdir -p "$CUDA_STUB_DIR"
            for lib in /usr/lib/x86_64-linux-gnu/libcuda.so* \
                       /usr/lib/x86_64-linux-gnu/libnvidia*.so*; do
              [ -e "$lib" ] && ln -sf "$lib" "$CUDA_STUB_DIR/"
            done
          fi
          export LD_LIBRARY_PATH="$CUDA_STUB_DIR:$LD_LIBRARY_PATH"

          # Python venv for voice pipeline
          if [ ! -d .venv ]; then
            echo "Creating Python venv for voice pipeline..."
            uv venv .venv
            uv pip install --python .venv/bin/python \
              openai-whisper \
              praat-parselmouth \
              librosa \
              soundfile \
              numpy
          fi
          source .venv/bin/activate

          # Generate self-signed cert for LAN HTTPS (if not present)
          if [ ! -f certs/server.pem ]; then
            echo "Generating self-signed certificate for LAN HTTPS..."
            mkdir -p certs
            openssl req -x509 -newkey rsa:2048 -nodes \
              -keyout certs/key.pem -out certs/server.pem \
              -days 365 -subj "/CN=learnspanish.local" \
              -addext "subjectAltName=IP:192.168.1.77,DNS:localhost" \
              2>/dev/null
            echo "Certificate generated. Trust certs/server.pem on client devices."
          fi

          echo ""
          echo "learnspanish dev shell ready"
          echo "  R:      $(R --version | head -1)"
          echo "  Python: $(python --version)"
          echo "  CUDA:   $(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null || echo 'not available')"
          echo ""
          echo "  Run app: Rscript -e 'setwd(\"$(pwd)\"); rhino::app()'"
          echo "  LAN URL: https://192.168.1.77:3838"
        '';
      };
    };
}
