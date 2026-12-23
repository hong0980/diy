include $(TOPDIR)/rules.mk

PKG_NAME:=clashoo
PKG_VERSION:=1.19.35
PKG_RELEASE:=1
PKG_LICENSE:=GPL3.0+
PKG_MAINTAINER:=kenzok8

include $(INCLUDE_DIR)/package.mk

define Package/clashoo
	SECTION:=net
	CATEGORY:=Network
	TITLE:=Clashoo (Mihomo)
	DEPENDS:=+ca-bundle +curl +yq +firewall4 +ucode +ucode-mod-fs +ucode-mod-uci +ip-full +coreutils-nohup +coreutils-timeout +kmod-inet-diag +kmod-nft-socket +kmod-nft-tproxy +kmod-tun +kmod-dummy +unzip +mihomo +sing-box
endef

define Package/clashoo/description
	Mihomo proxy core with runtime environment for Clashoo.
endef

define Package/clashoo/conffiles
/etc/config/clashoo
endef

define Build/Prepare
	$(Build/Prepare/Default)
endef

define Build/Compile
endef

define Package/clashoo/install
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_DIR) $(1)/etc/clashoo
	$(INSTALL_DIR) $(1)/etc/clashoo/provider
	$(INSTALL_DIR) $(1)/etc/clashoo/proxyprovider
	$(INSTALL_DIR) $(1)/etc/clashoo/ruleprovider
	$(INSTALL_DIR) $(1)/usr/share/clashoo
	$(INSTALL_DIR) $(1)/usr/share/clashbackup
	$(INSTALL_DIR) $(1)/usr/share/clashoo/config
	$(INSTALL_DIR) $(1)/usr/share/clashoo/config/sub
	$(INSTALL_DIR) $(1)/usr/share/clashoo/config/upload
	$(INSTALL_DIR) $(1)/usr/share/clashoo/config/custom
	$(INSTALL_DIR) $(1)/usr/share/nftables.d/chain-pre/input
	$(INSTALL_DIR) $(1)/usr/share/nftables.d/chain-pre/forward

	$(INSTALL_BIN) $(CURDIR)/files/etc/init.d/clashoo $(1)/etc/init.d/clashoo
	$(INSTALL_CONF) $(CURDIR)/files/etc/config/clashoo $(1)/etc/config/clashoo
	$(LN) /var/run/clash/fw4_tun_input.nft $(1)/usr/share/nftables.d/chain-pre/input/99-clashoo-tun.nft
	$(LN) /var/run/clash/fw4_tun_forward.nft $(1)/usr/share/nftables.d/chain-pre/forward/99-clashoo-tun.nft
	$(INSTALL_DATA) $(CURDIR)/files/etc/config/clashoo $(1)/usr/share/clashoo/clashoo.default
	$(CP) $(CURDIR)/files/usr/share/clashoo/* $(1)/usr/share/clashoo/

	$(INSTALL_DIR) $(1)/usr/share/clashoo/bin
	$(LN) /usr/bin/mihomo $(1)/usr/share/clashoo/bin/mihomo-stable
	$(LN) /usr/bin/sing-box $(1)/usr/share/clashoo/bin/sing-box-stable
endef

$(eval $(call BuildPackage,clashoo))
