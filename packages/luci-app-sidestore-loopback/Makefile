include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-sidestore-loopback
PKG_VERSION:=1.0.0
PKG_RELEASE:=2
PKG_LICENSE:=MIT

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-sidestore-loopback
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI support for SideStore Loopback
  DEPENDS:=+luci-base +rpcd +firewall4
  PKGARCH:=all
endef

define Package/luci-app-sidestore-loopback/description
  Reflects traffic sent to a target IPv4 address (default 10.7.0.1) back to the
  originating device via nftables prerouting notrack so iOS SideStore works
  without LocalDevVPN. Ported from iStoreOS setup.
endef

define Package/luci-app-sidestore-loopback/conffiles
/etc/config/sidestore_loopback
endef

define Build/Compile
endef

define Package/luci-app-sidestore-loopback/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/sidestore_loopback $(1)/etc/config/sidestore_loopback

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/sidestore-loopback $(1)/etc/init.d/sidestore-loopback

	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(INSTALL_DATA) ./files/usr/share/luci/menu.d/luci-app-sidestore-loopback.json $(1)/usr/share/luci/menu.d/luci-app-sidestore-loopback.json

	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./files/usr/share/rpcd/acl.d/luci-app-sidestore-loopback.json $(1)/usr/share/rpcd/acl.d/luci-app-sidestore-loopback.json

	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/sidestore-loopback
	$(INSTALL_DATA) ./files/www/luci-static/resources/view/sidestore-loopback/overview.js $(1)/www/luci-static/resources/view/sidestore-loopback/overview.js
endef

$(eval $(call BuildPackage,luci-app-sidestore-loopback))
