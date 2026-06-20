#!/usr/bin/env python3
"""
Headless auto-driver for the v2 installer — boots the Arch ISO in QEMU (UEFI),
runs install/v2/*.sh end-to-end over a serial console with no human, then boots
the installed disk and asserts it reaches a `login:` prompt. Exit 0 = success.

stdlib only (no expect/pexpect). Usage:
    python3 install/vm-autotest.py [path-to-arch.iso]

How the awkward bits are handled:
 - The installer needs UEFI (efivars) AND a serial console to be driven blind.
   archiso's normal boot gives neither headless, so we direct-boot the ISO kernel
   via OVMF (`-kernel` => EFI-stub boot => efivars present) with console=ttyS0.
 - Disk is attached if=ide so it shows as /dev/sda (the installer's default).
 - The installed system has no serial console, so after install (disk still
   mounted) we append console=ttyS0 to its loader entry — TEST ONLY — so the
   verify boot is observable on serial. Production config is untouched.
 - OVMF_VARS is reused between phases so the NVRAM boot entry written during
   install survives into the verify boot (the original "boot bug").
"""
import os, sys, glob, shutil, socket, subprocess, time, re, select

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(REPO, "install", "vm-test")
SHARED = os.path.join(WORK, "shared")
DISK = os.path.join(WORK, "disk.qcow2")
VARS = os.path.join(WORK, "OVMF_VARS.fd")
SOCK = os.path.join(WORK, "serial.sock")
SERIAL_LOG = os.path.join(SHARED, "autotest-serial.log")

HOST, USER = "testbox", "tester"
ROOT_PASS, USER_PASS = "Rootpass-11111", "Userpass-22222"   # distinct on purpose

OVMF_CANDIDATES = [
    "/usr/share/edk2/x64/OVMF_CODE.4m.fd",
    "/usr/share/edk2/x64/OVMF_CODE.fd",
    "/usr/share/edk2-ovmf/x64/OVMF_CODE.fd",
    "/usr/share/OVMF/OVMF_CODE.fd",
]


def die(msg):
    print(f"\n[autotest] FAIL: {msg}", file=sys.stderr)
    sys.exit(1)


def find_ovmf():
    for c in OVMF_CANDIDATES:
        if os.path.isfile(c):
            return c, c.replace("CODE", "VARS")
    die("OVMF firmware not found — pacman -S edk2-ovmf")


def iso_label(iso):
    return subprocess.check_output(
        ["blkid", "-o", "value", "-s", "LABEL", iso]).decode().strip()


def extract(iso, member, dest):
    with open(dest, "wb") as f:
        subprocess.check_call(["bsdtar", "-xOf", iso, member], stdout=f)


class VM:
    """Drive one QEMU boot over a unix-socket serial line."""

    def __init__(self, args, logf):
        self.logf = logf
        self.proc = subprocess.Popen(args)
        # qemu creates the listening socket asynchronously; retry the connect.
        self.s = None
        for _ in range(100):
            try:
                self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.s.connect(SOCK)
                break
            except OSError:
                self.s.close()
                time.sleep(0.1)
        if self.s is None:
            die("could not connect to QEMU serial socket")
        self.buf = ""
        self.n = 0

    def expect_opt(self, patterns, timeout):
        """Return index of the first of `patterns` (regex) to appear, or None."""
        pats = [re.compile(p) for p in patterns]
        end = time.time() + timeout
        while True:
            for i, p in enumerate(pats):
                m = p.search(self.buf)
                if m:
                    self.buf = self.buf[m.end():]   # consume up to match
                    return i
            remain = end - time.time()
            if remain <= 0:
                return None
            r, _, _ = select.select([self.s], [], [], min(remain, 5))
            if r:
                data = self.s.recv(65536)
                if data:
                    text = data.decode("utf-8", "replace")
                    self.buf += text
                    self.logf.write(text)
                    self.logf.flush()

    def expect(self, patterns, timeout):
        i = self.expect_opt(patterns, timeout)
        if i is None:
            tail = self.buf[-1000:].replace("\r", "")
            die(f"timeout waiting for {patterns}\n--- recent serial ---\n{tail}")
        return i

    def send(self, line):
        # CR (Enter), not LF: zsh's line editor runs the serial tty in raw mode
        # and binds accept-line to Return — a bare \n is typed but never executes.
        self.s.sendall((line + "\r").encode())

    def ready(self, timeout=300):
        """Block until a shell echoes our sentinel. The serial getty does NOT
        autologin (only tty1 does), so log in as root (live root is passwordless)
        when prompted. Sentinel-matching avoids the colored PS1's charset escapes."""
        end = time.time() + timeout
        while time.time() < end:
            # login: -> root, Password: -> empty. Already-in-shell -> sentinel echoes.
            i = self.expect_opt(["login:", "__READY__"], 12)
            if i == 1:
                return
            if i == 0:
                self.send("root")
                if self.expect_opt(["Password:"], 5) is not None:
                    self.send("")               # passwordless live root
            self.send('echo __RE""ADY__')        # prints __READY__, not the typed echo
            if self.expect_opt(["__READY__"], 8) is not None:
                return
        die("never reached a live shell")

    def run(self, cmd, timeout=120):
        """Run a non-interactive command, wait for it, and assert it succeeded.
        The marker carries $? so a silent failure can't slip past."""
        self.n += 1
        self.send(f'{cmd} ; echo __O""K_{self.n}__$?_')   # split so the echo can't self-match
        i = self.expect([f"__OK_{self.n}__0_", rf"__OK_{self.n}__[1-9]\d*_"], timeout)
        if i == 1:
            die(f"command failed in guest: {cmd}")

    def wait_exit(self, timeout):
        try:
            self.proc.wait(timeout)
        except subprocess.TimeoutExpired:
            self.kill()

    def kill(self):
        try:
            self.proc.terminate()
            self.proc.wait(10)
        except Exception:
            self.proc.kill()
        try:
            self.s.close()
        except Exception:
            pass


def kvm_args():
    return ["-enable-kvm", "-cpu", "host"] if os.access("/dev/kvm", os.W_OK) else []


def base_qemu(code):
    return [
        "qemu-system-x86_64", *kvm_args(),
        "-m", "4096", "-smp", str(os.cpu_count()),
        "-machine", "q35",
        "-drive", f"if=pflash,format=raw,readonly=on,file={code}",
        "-drive", f"if=pflash,format=raw,file={VARS}",
        "-drive", f"file={DISK},format=qcow2,if=ide",   # => /dev/sda in guest
        "-nic", "user,model=virtio-net-pci",
        "-chardev", f"socket,id=s0,path={SOCK},server=on,wait=off",
        "-serial", "chardev:s0",
        "-display", "none", "-no-reboot",
    ]


def install_phase(iso, code, label, kernel, initrd):
    print("[autotest] phase 1: install")
    args = base_qemu(code) + [
        "-kernel", kernel, "-initrd", initrd,
        "-append",
        f"archisobasedir=arch archisolabel={label} console=tty0 console=ttyS0,115200",
        "-cdrom", iso,
        "-virtfs",
        f"local,path={REPO},mount_tag=archconf,security_model=none,readonly=on",
    ]
    with open(SERIAL_LOG, "w") as logf:
        vm = VM(args, logf)
        vm.ready(300)                                  # live ISO -> root shell
        vm.run("mkdir -p /root/arch-conf && "
               "mount -t 9p -o trans=virtio,version=9p2000.L archconf /root/arch-conf && "
               "test -f /root/arch-conf/install/v2/install.sh")

        vm.send("bash /root/arch-conf/install/v2/install.sh")
        vm.expect(["Hostname:"], 60);                 vm.send(HOST)
        vm.expect(["Username:"], 30);                 vm.send(USER)
        vm.expect([r"Target disk to WIPE"], 30);      vm.send("/dev/sda")
        vm.expect([r"confirm:"], 30);                 vm.send("/dev/sda")

        # partition -> format -> reflector -> pacstrap (slow) -> chroot starts.
        vm.expect(["Set ROOT password:"], 900)
        vm.expect(["New password:"], 30);             vm.send(ROOT_PASS)
        vm.expect(["Retype new password:"], 30);      vm.send(ROOT_PASS)
        vm.expect([f"Set {USER} password:"], 60)
        vm.expect(["New password:"], 30);             vm.send(USER_PASS)
        vm.expect(["Retype new password:"], 30);      vm.send(USER_PASS)

        # chroot installs the full package layer here (firefox/rust/base-devel —
        # a big download), then install.sh prints "Done. Now: umount -R /mnt".
        vm.expect([r"umount -R /mnt"], 1800)
        vm.ready(60)                                   # resync to a shell

        # Assert the repo landed in the user's home so stage-3 works on the metal.
        vm.run(f"test -f /mnt/home/{USER}/arch-conf/config/sway/config")
        vm.run(f"test -f /mnt/home/{USER}/arch-conf/install/post-install.sh")

        # TEST-ONLY: make the installed system talk on serial so we can see login.
        vm.run(r"sed -i 's#^options .*#& console=ttyS0,115200#' "
               "/mnt/boot/loader/entries/arch.conf")
        vm.run("umount -R /mnt", 60)
        vm.send("poweroff")
        vm.wait_exit(120)
    print("[autotest] phase 1 OK (install completed, disk written)")


def verify_phase(code):
    print("[autotest] phase 2: boot from disk (no ISO, no -kernel)")
    args = base_qemu(code)   # firmware boots the ESP via the NVRAM entry
    with open(SERIAL_LOG, "a") as logf:
        vm = VM(args, logf)
        # Reach the serial login (greetd takes vt1; console=ttyS0 spawns serial-getty).
        vm.expect([f"{HOST} login:"], 240)
        # Actually LOG IN with the user password — proves the install set the creds
        # we think it did (a prompt alone doesn't; that let a bad password slip by).
        vm.send(USER)
        vm.expect(["Password:"], 30)
        vm.send(USER_PASS)
        # Retry the sentinel: if login succeeded the shell (once it finishes starting)
        # echoes __VERIFIED__; if the password was wrong we sit at "login:" and it
        # never appears. The loop avoids racing the shell's startup.
        ok = False
        for _ in range(15):
            vm.send('echo __VERI""FIED__')
            if vm.expect_opt(["__VERIFIED__"], 4) is not None:
                ok = True
                break
        if not ok:
            die(f"login as {USER} failed — install did not set the expected password")
        # Config landed AND applied at boot (all readable as the user, no sudo).
        vm.run("grep -qx 180 /proc/sys/vm/swappiness")       # zram sysctl tuning
        vm.run("swapon --show | grep -q zram")               # zram swap is active
        vm.run("grep -q '^ENABLED=yes' /etc/ufw/ufw.conf")   # ufw actually enabled
        vm.kill()
    print(f"[autotest] phase 2 OK — login + zram/ufw config verified.")


def main():
    iso = sys.argv[1] if len(sys.argv) > 1 else None
    if not iso:
        found = sorted(glob.glob(os.path.join(REPO, "archlinux-*.iso")), reverse=True)
        iso = found[0] if found else None
    if not iso or not os.path.isfile(iso):
        die("no ISO — pass one: python3 install/vm-autotest.py <iso>")
    if not shutil.which("qemu-system-x86_64"):
        die("qemu not installed — pacman -S qemu-full")

    code, vars_src = find_ovmf()
    label = iso_label(iso)
    os.makedirs(SHARED, exist_ok=True)

    # Fresh disk + fresh NVRAM for a clean run.
    for f in (DISK, VARS, SOCK):
        if os.path.exists(f):
            os.remove(f)
    subprocess.check_call(["qemu-img", "create", "-f", "qcow2", DISK, "20G"],
                          stdout=subprocess.DEVNULL)
    shutil.copy(vars_src, VARS)

    kernel = os.path.join(WORK, "vmlinuz")
    initrd = os.path.join(WORK, "initramfs.img")
    print(f"[autotest] extracting kernel/initramfs from {os.path.basename(iso)} (label {label})")
    extract(iso, "arch/boot/x86_64/vmlinuz-linux", kernel)
    extract(iso, "arch/boot/x86_64/initramfs-linux.img", initrd)

    t0 = time.time()
    install_phase(iso, code, label, kernel, initrd)
    verify_phase(code)
    print(f"\n[autotest] PASS in {int(time.time()-t0)}s. Serial log: {SERIAL_LOG}")


if __name__ == "__main__":
    main()
