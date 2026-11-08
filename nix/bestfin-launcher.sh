#!@runtimeShell@
# Launcher do BestFin para o pacote Nix (GUI, TUI e CLI no mesmo binário).
#
# O embedder GTK do Linux inicializa display + EGL ANTES de o Dart despachar o
# subcomando — vale até para `tui`, `add`, `sync`, `syncd` e `--help`, que nunca
# abrem janela. Em máquina sem sessão gráfica (SSH, TTY puro, systemd) o binário
# aborta com "cannot open display" e, mesmo com Xvfb, com "No provider of
# eglGetPlatformDisplayEXT found" (Xvfb não oferece EGL/DRI).
#
# Aqui: com sessão gráfica nada muda; sem ela, o processo roda sob Xvfb com Mesa
# em llvmpipe (software), mantendo o stdin/stdout reais do terminal.
set -euo pipefail

export PATH="@xdgUtils@:$PATH"
export GDK_BACKEND=x11
export XDG_DOCUMENTS_DIR="${XDG_DOCUMENTS_DIR:-$HOME/Documents}"
mkdir -p "$XDG_DOCUMENTS_DIR"

if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
  export LD_LIBRARY_PATH="@mesa@/lib:@libglvnd@/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  export __EGL_VENDOR_LIBRARY_DIRS="${__EGL_VENDOR_LIBRARY_DIRS:-@mesa@/share/glvnd/egl_vendor.d}"
  export LIBGL_ALWAYS_SOFTWARE=1
  export GALLIUM_DRIVER=llvmpipe
  exec @xvfbRun@ -a @binary@ "$@"
fi

exec @binary@ "$@"
