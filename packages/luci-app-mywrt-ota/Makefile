include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-mywrt-ota
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-mywrt-ota
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Self-hosted GitHub Release OTA updater for custom ImmortalWrt builds
  DEPENDS:=+luci-base +rpcd +rpcd-mod-file +curl +ca-bundle +jsonfilter
  PKGARCH:=all
endef

define Package/luci-app-mywrt-ota/description
  Checks version.json from your own GitHub Release repository, verifies SHA256,
  gzip integrity, and fixed partition sizes, backs up configs to /mnt/data, and
  runs sysupgrade while preserving extra data partitions.
endef

define Package/luci-app-mywrt-ota/conffiles
/etc/config/mywrt_ota
endef

define Build/Compile
endef

define Package/luci-app-mywrt-ota/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/mywrt_ota $(1)/etc/config/mywrt_ota

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/mywrt-ota $(1)/usr/bin/mywrt-ota

	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(INSTALL_DATA) ./files/usr/share/luci/menu.d/luci-app-mywrt-ota.json $(1)/usr/share/luci/menu.d/luci-app-mywrt-ota.json

	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./files/usr/share/rpcd/acl.d/luci-app-mywrt-ota.json $(1)/usr/share/rpcd/acl.d/luci-app-mywrt-ota.json

	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/mywrt-ota
	$(INSTALL_DATA) ./files/www/luci-static/resources/view/mywrt-ota/overview.js $(1)/www/luci-static/resources/view/mywrt-ota/overview.js
endef

$(eval $(call BuildPackage,luci-app-mywrt-ota))
