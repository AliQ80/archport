# Maintainer: Ali Karam <your-email@example.com>
pkgname=archport
pkgver=0.1.0
pkgrel=1
pkgdesc="Portable Arch package list manager and installer (main/AUR/Flathub)"
arch=('any')
url="https://github.com/your-username/archport"
license=('MIT')
depends=('bash' 'gum' 'paru' 'flatpak')
source=("$pkgname")
md5sums=('SKIP')

package() {
  install -Dm755 "$srcdir/$pkgname" "$pkgdir/usr/bin/$pkgname"
}
