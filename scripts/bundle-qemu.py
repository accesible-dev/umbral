#!/usr/bin/env python3
"""Copia QEMU, qemu-img y swtpm de Homebrew dentro de Umbral.app.

- Ejecutables a Contents/MacOS.
- Bibliotecas dinámicas (todas las que no son del sistema, recursivamente)
  a Contents/Frameworks, reescribiendo sus rutas con install_name_tool para
  que apunten a @executable_path/../Frameworks o @loader_path.
- Firmware UEFI (edk2-aarch64-code.fd, edk2-arm-vars.fd) a Contents/Resources/qemu.
- Registra versiones y licencias en Contents/Resources/qemu/VERSIONS.txt.

Uso: python3 scripts/bundle-qemu.py ruta/a/Umbral.app
"""
import os
import shutil
import subprocess
import sys

BREW = subprocess.run(["brew", "--prefix"], capture_output=True, text=True, check=True).stdout.strip()
SYSTEM_PREFIXES = ("/usr/lib/", "/System/")


def run(*args):
    return subprocess.run(list(args), capture_output=True, text=True, check=True).stdout


def deps(path):
    """Dependencias declaradas (otool -L), sin la primera línea."""
    out = run("otool", "-L", path).splitlines()[1:]
    result = []
    for line in out:
        line = line.strip()
        if not line:
            continue
        result.append(line.split(" (")[0])
    return result


def rpaths(path):
    out = run("otool", "-l", path).splitlines()
    paths = []
    for i, line in enumerate(out):
        if "cmd LC_RPATH" in line:
            for j in range(i, min(i + 4, len(out))):
                if out[j].strip().startswith("path "):
                    paths.append(out[j].strip().split(" ")[1])
    return paths


def resolve(dep, origin):
    """Convierte @rpath, @loader_path y rutas de Homebrew en rutas reales."""
    if dep.startswith("@rpath/"):
        name = dep[len("@rpath/"):]
        for rp in rpaths(origin):
            base = rp.replace("@loader_path", os.path.dirname(origin)).replace(
                "@executable_path", os.path.dirname(origin))
            cand = os.path.join(base, name)
            if os.path.exists(cand):
                return os.path.realpath(cand)
        cand = os.path.join(BREW, "lib", name)
        return os.path.realpath(cand) if os.path.exists(cand) else None
    if dep.startswith("@loader_path/"):
        cand = os.path.join(os.path.dirname(origin), dep[len("@loader_path/"):])
        return os.path.realpath(cand) if os.path.exists(cand) else None
    if dep.startswith("@executable_path/"):
        return None
    if dep.startswith(SYSTEM_PREFIXES):
        return None
    return os.path.realpath(dep) if os.path.exists(dep) else None


def main():
    app = sys.argv[1]
    macos = os.path.join(app, "Contents", "MacOS")
    frameworks = os.path.join(app, "Contents", "Frameworks")
    share = os.path.join(app, "Contents", "Resources", "qemu")
    os.makedirs(frameworks, exist_ok=True)
    os.makedirs(share, exist_ok=True)

    executables = []
    for tool in ("qemu-system-aarch64", "qemu-img", "swtpm"):
        src = os.path.realpath(os.path.join(BREW, "bin", tool))
        if not os.path.exists(src):
            if tool == "swtpm":
                print("Aviso: swtpm no está instalado; Umbral funcionará sin TPM")
                continue
            sys.exit(f"Falta {src}. Ejecuta: brew install qemu swtpm")
        dst = os.path.join(macos, tool)
        shutil.copy2(src, dst)
        os.chmod(dst, 0o755)
        executables.append((dst, src))

    # Recorrido de dependencias
    copied = {}  # ruta real original -> nombre en Frameworks
    queue = list(executables)
    while queue:
        target, origin = queue.pop()
        for dep in deps(target):
            real = resolve(dep, origin)
            if real is None:
                continue
            name = os.path.basename(real)
            if real not in copied:
                dst = os.path.join(frameworks, name)
                if not os.path.exists(dst):
                    shutil.copy2(real, dst)
                    os.chmod(dst, 0o644)
                copied[real] = name
                queue.append((dst, real))
            is_lib = target.startswith(frameworks)
            new = ("@loader_path/" if is_lib else "@executable_path/../Frameworks/") + name
            subprocess.run(["install_name_tool", "-change", dep, new, target],
                           check=True, capture_output=True)

    for name in set(copied.values()):
        lib = os.path.join(frameworks, name)
        subprocess.run(["install_name_tool", "-id", "@rpath/" + name, lib], check=True, capture_output=True)

    # Las rutas de búsqueda antiguas de Homebrew ya no hacen falta.
    for target, _ in executables:
        for rp in rpaths(target):
            subprocess.run(["install_name_tool", "-delete_rpath", rp, target], capture_output=True)

    # Comprobación: ninguna dependencia debe apuntar fuera del paquete.
    problems = []
    for folder in (macos, frameworks):
        for name in os.listdir(folder):
            path = os.path.join(folder, name)
            if name == "Umbral" or not os.path.isfile(path):
                continue
            for dep in deps(path):
                if dep.startswith(BREW) or dep.startswith("/usr/local/"):
                    problems.append(f"{name} -> {dep}")
    if problems:
        sys.exit("Dependencias sin reubicar:\n" + "\n".join(problems))

    # Firmware
    qemu_share = os.path.join(BREW, "share", "qemu")
    for fw in ("edk2-aarch64-code.fd", "edk2-arm-vars.fd", "efi-virtio.rom", "efi-e1000e.rom"):
        src = os.path.join(qemu_share, fw)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(share, fw))
    # Mapas de teclado (los usa la ventana gráfica de QEMU)
    keymaps = os.path.join(qemu_share, "keymaps")
    if os.path.isdir(keymaps):
        shutil.copytree(keymaps, os.path.join(share, "keymaps"), dirs_exist_ok=True)

    # Versiones y licencias (GPL: se indica dónde obtener el código fuente)
    versions = run(os.path.join(macos, "qemu-system-aarch64"), "--version").splitlines()[0]
    info = [f"QEMU: {versions}"]
    for formula in ("qemu", "swtpm", "libtpms", "glib", "pixman", "libusb", "gnutls"):
        try:
            info.append(f"{formula}: " + run("brew", "list", "--versions", formula).strip())
        except subprocess.CalledProcessError:
            pass
    info.append("")
    info.append("Código fuente: https://www.qemu.org/download/ y https://github.com/stefanberger/swtpm")
    info.append("Recetas de compilación: https://github.com/Homebrew/homebrew-core")
    with open(os.path.join(share, "VERSIONS.txt"), "w") as f:
        f.write("\n".join(info) + "\n")
    print("\n".join(info))
    print(f"Bibliotecas integradas: {len(set(copied.values()))}")


if __name__ == "__main__":
    main()
