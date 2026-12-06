#!/usr/bin/env bash
# irm https://x.ai/cli/install.ps1 | iex
rm -rf openwrt
TOKEN=()
[[ -n $GH_TOKEN ]] && TOKEN=(-H "Authorization: token $GH_TOKEN")
# qb_version=$(curl -sL "${TOKEN[@]}" https://api.github.com/repos/userdocs/qbittorrent-nox-static/releases \
# 	| jq -r '.[].tag_name | ltrimstr("release-") | select(contains("_v1."))' \
# 	| grep -E '_v1\.[0-9]+' \
# 	| sort -Vr | uniq | head -n1
# )

op_cache=$(
	page=1
	while (( page <= 20 )); do
		body=$(curl -sL "${TOKEN[@]}" "https://api.github.com/repos/hong0980/Actions-OpenWrt/releases?page=$page&per_page=15")
		[[ $body != \[* ]] && break
		grep -oP '"browser_download_url": "\K[^"]*-cache[^"]*' <<< "$body"
		((page++))
	done
	curl -sL "${TOKEN[@]}" https://api.github.com/repos/hong0980/OpenWrt-Cache/releases \
		| grep -oP '"browser_download_url": "\K[^"]*cache[^"]*'
)

# curl -s https://api.github.com/repos/kiddin9/kwrt-packages/contents/ | jq -r '.[] | select(.type == "dir" and (.name | startswith(".") | not)) | .name' > kiddin9_packages

color() {
	case $1 in
		cr) echo -e "\e[1;31m$2\e[0m" ;;  # 红色
		cg) echo -e "\e[1;32m$2\e[0m" ;;  # 绿色
		cy) echo -e "\e[1;33m$2\e[0m" ;;  # 黄色
		cb) echo -e "\e[1;34m$2\e[0m" ;;  # 蓝色
		cm) echo -e "\e[1;35m$2\e[0m" ;;  # 紫色
		cc) echo -e "\e[1;36m$2\e[0m" ;;  # 青色
		cw) echo -e "\e[1;37m$2\e[0m" ;;  # 白色
		cd) echo -e "\e[1;90m$2\e[0m" ;;  # 灰色
		co) echo -e "\e[1;91m$2\e[0m" ;;  # 浅红色
		cg2) echo -e "\e[1;92m$2\e[0m" ;;  # 浅绿色
		cy2) echo -e "\e[1;93m$2\e[0m" ;;  # 浅黄色
		cb2) echo -e "\e[1;94m$2\e[0m" ;;  # 浅蓝色
		cm2) echo -e "\e[1;95m$2\e[0m" ;;  # 浅紫色
		cc2) echo -e "\e[1;96m$2\e[0m" ;;  # 浅青色
	esac
}

status() {
	local check=$? end_time=$(date '+%H:%M:%S')
	_date=" ==>用时 $[$(date +%s -d "$end_time") - $(date +%s -d "$begin_time")] 秒"
	[[ $_date =~ [0-9]+ ]] || _date=""
	if [[ $CHECK -eq 0 ]]; then
		printf "%35s %s %s %s %s %-6s %s\n" `echo -e "[ $(color cg ✔)\e[1;39m ]${_date}"`
	else
		printf "%35s %s %s %s %s %-6s %s\n" `echo -e "[ $(color cr ✕)\e[1;39m ]${_date}"`
	fi
}

find_first_dir() {
	find $1 -maxdepth 5 -type d -name "$2" -print -quit 2>/dev/null
}

create_directory() {
	for dir in "$@"; do
		mkdir -p "$dir" 2>/dev/null || return 1
		return 0
	done
}

add_package() {
	for z in $@; do
		[[ $z =~ ^# ]] || echo "CONFIG_PACKAGE_$z=y" >>.config
	done
}

add_busybox() {
	local config_file="package/utils/busybox/Config-defaults.in"
	for z in $@; do
		[[ "$z" =~ ^# ]] && continue
		local str=$(echo "$z" | tr 'a-z' 'A-Z')
		grep -q "BUSYBOX_DEFAULT_$str$" "$config_file" && \
		sed -i "/^config BUSYBOX_DEFAULT_$str$/{n;n;/default /!{s/$/\n\tdefault y/};/default /s/default .*/default y/}" "$config_file" #&& _printf "$(color cb 添加) busybox_$z [ $(color cb ✔) ]"
	done
}

del_package() {
	for z in $@; do
		[[ $z =~ ^# ]] || echo "# CONFIG_PACKAGE_$z is not set" >> .config
		# [[ $z =~ ^# ]] || sed -Ei "s/(CONFIG_PACKAGE_.*$z)=y/# \1 is not set/" .config
	done
}

_printf() {
	IFS=' ' read -r param1 param2 param3 param4 param5 <<< "$1"
	printf "%s %-40s %s %s %s\n" "$param1" "$param2" "$param3" "$param4" "$param5"
}

lan_ip() {
	sed -i '/lan) ipad/s/".*"/"'"${IP:-$1}"'"/' $config_generate
}

git_diff() {
	[[ $# -lt 1 ]] && return
	local original_dir=$(pwd)
	for i in $@; do
		if [[ $i =~ ^feeds ]]; then
			cd $(cut -d'/' -f1-2 <<< "$i") || return 1
			i=$(cut -d'/' -f3- <<< "$i")
		fi

		if [[ -d "$i" || -f "$i" ]]; then
			patch_file="$GITHUB_WORKSPACE/firmware/${REPO}-${REPO_BRANCH}-${i##*/}.patch"
			git diff -- "$i" > "$patch_file"
			[[ -s "$patch_file" ]] && _printf "$(color cm 生成) ${patch_file##*/} [ $(color cg ✔) ]" || rm "$patch_file"
		fi
		cd "$original_dir"
	done
}

git_apply() {
	[[ $# -lt 1 || $1 =~ ^# ]] && return
	local patch_source=$1 path=$2 original_dir=$(pwd)
	[[ -n $path ]] && {
		[[ -d $path ]] && cd "$path" || { echo -e "$(color cr '无法进入目录'): $path"; return 1; }
	}

	if [[ $patch_source =~ ^http ]]; then
		wget -qO- "$patch_source" | git apply --ignore-whitespace > /dev/null 2>&1
	elif [[ -f $patch_source ]]; then
		git apply --ignore-whitespace < "$patch_source" > /dev/null 2>&1
	else
		echo -e "$(color cr '无效的补丁源：') $patch_source"
		cd "$original_dir"
		return 1
	fi

	[[ $? -eq 0 ]] \
		&& _printf "$(color cm 执行) ${patch_source##*/} [ $(color cg ✔) ]" \
		|| _printf "$(color cr 执行) ${patch_source##*/} [ $(color cr ✕) ]"
	cd "$original_dir"
}

create_feed() {
	local patch="$1"
	local dir_path="$patch/$2"
	create_directory "$dir_path"
	ln -sf $(pwd)/$dir_path package/feeds/packages/$2 2>/dev/null && return 0
	return 1
}

# clone_dir() {
# 	[[ $# -lt 1 ]] && return 1
# 	local repo_url branch temp_dir=$(mktemp -d) find_dir="package feeds target"
# 	trap 'rm -rf "$temp_dir"' EXIT INT TERM
# 	if [[ $1 == */* ]]; then
# 		repo_url="$1"
# 		shift
# 	else
# 		branch="-b $1 --single-branch"
# 		repo_url="$2"
# 		shift 2
# 	fi
# 	if [[ $1 =~ ^(package|feeds|target)$ ]]; then
# 		find_dir="$1"
# 		shift
# 	fi
# 	[[ $repo_url =~ ^https?:// ]] || repo_url="https://github.com/$repo_url"

# 	local depth_arg="--depth 1"
# 	[[ $repo_url =~ nikkinikki-org ]] && depth_arg=""

# 	git clone -q $branch $depth_arg "$repo_url" $temp_dir 2>/dev/null || {
# 		_printf "$(color cr 拉取) $repo_url [ $(color cr ✕) ]"
# 		return 1
# 	}

# 	[[ $repo_url =~ nikkinikki-org ]] && (cd "$temp_dir" && git reset --hard cd3a9ec)

# 	[[ $REPO_BRANCH =~ master && $repo_url =~ hong0980/build ]] && set -- "$@" python-chardet

# 	[[ $repo_url =~ sbwml && $REPO =~ openwrt ]] && set -- "$@" \
# 		"ipt2socks" "microsocks" "naiveproxy" "pdnsd" "redsocks2" "tcping" "tuic-client" \
# 		"v2ray-core" "v2ray-geodata" "v2ray-plugin" "xray-plugin" "hysteria"

# 	for target_dir in $@; do
# 		local source_dir current_dir destination_dir
# 		# [[ $target_dir =~ ^luci-app ]] && create_feed feeds/luci/applications $target_dir
# 		if [[ ${repo_url##*/} == ${target_dir} ]]; then
# 			mv -f ${temp_dir} ${target_dir}
# 			source_dir=${target_dir}
# 		else
# 			source_dir=$(find_first_dir "$temp_dir" "$target_dir")
# 		fi
# 		[[ -d "$source_dir" ]] || continue
# 		current_dir=$(find_first_dir "$find_dir" "$target_dir")
# 		destination_dir="${current_dir:-package/A/$target_dir}"

# 		[[ -d "$current_dir" ]] && rm -rf "../$(basename "$current_dir")" && mv -f "$current_dir" ../
# 		if mv -f "$source_dir" "${destination_dir%/*}"; then
# 			if [[ -d "$current_dir" ]]; then
# 				_printf "$(color cg 替换) $target_dir [ $(color cg ✔) ]"
# 			else
# 				_printf "$(color cb 添加) $target_dir [ $(color cb ✔) ]"
# 			fi
# 		fi
# 	done
# }

clone_dir() {
	[[ $# -lt 1 ]] && return 1
	local repo_url branch temp_dir=$(mktemp -d) find_dir="package feeds target"
	trap 'rm -rf "$temp_dir"' EXIT INT TERM
	if [[ $1 == */* ]]; then
		repo_url="$1"
		shift
	else
		branch="-b $1 --single-branch"
		repo_url="$2"
		shift 2
	fi
	if [[ $1 =~ ^(package|feeds|target)$ ]]; then
		find_dir="$1"
		shift
	fi
	[[ $repo_url =~ ^https?:// ]] || repo_url="https://github.com/$repo_url"

	local depth_arg="--depth 1"
	[[ $repo_url =~ nikkinikki-org ]] && depth_arg=""

	git clone -q $branch $depth_arg "$repo_url" $temp_dir 2>/dev/null || {
		_printf "$(color cr 拉取) $repo_url [ $(color cr ✕) ]"
		return 1
	}

	[[ $repo_url =~ nikkinikki-org ]] && (cd "$temp_dir" && git reset --hard cd3a9ec)

	[[ $REPO_BRANCH =~ master && $repo_url =~ hong0980/build ]] && set -- "$@" python-chardet

	[[ $repo_url =~ sbwml && $REPO =~ openwrt ]] && set -- "$@" \
		"ipt2socks" "microsocks" "naiveproxy" "pdnsd" "redsocks2" "tcping" "tuic-client" \
		"v2ray-core" "v2ray-geodata" "v2ray-plugin" "xray-plugin" "hysteria"

	# ① 只定位不搬运: 自动适配 "同名子目录是包" / "仓库根是包" 两种结构
	# 仓库第一层同名目录优先, 避开 find -print -quit 先命中
	#    别的包内部的同名子目录; 没有同名子目录且仓库名==目标名时, 仓库根就是该包(深度0)
	local target_dir source_dir rel slashes depth
	local -a queue=()
	for target_dir in "$@"; do
		source_dir=$(find_first_dir "$temp_dir" "$target_dir")
		if [[ $target_dir == "$repo_name" ]]; then
			if [[ -n $source_dir && -f $source_dir/Makefile ]]; then
				:                                # ① 同名子目录带 Makefile -> 子目录就是包
			elif [[ -f $temp_dir/Makefile ]]; then
				source_dir=$temp_dir             # ② 根直接是 Makefile 结构 -> 根就是包
			elif [[ -z $source_dir ]]; then
				source_dir=$temp_dir             # ③ 无同名子目录 -> 根当作包
			fi                                   # ④ 同名子目录无 Makefile 且根无 -> 仍用子目录
		fi
		[[ -n $source_dir ]] || continue
		if [[ $source_dir == "$temp_dir" ]]; then
			depth=0                              # 仓库根 -> 最后安装
		else
			rel=${source_dir#"$temp_dir"/}
			slashes=${rel//[!\/]/}
			depth=$(( ${#slashes} + 1 ))
		fi
		queue+=("$depth"$'\t'"$target_dir"$'\t'"$source_dir")
	done

	# ② 深度大的先装: 嵌套子包先取出, 仓库根(深度0)最后 -> 与参数顺序无关
	local current_dir destination_dir other skipped_dir nested
	local -a skipped=()
	while IFS=$'\t' read -r depth target_dir source_dir; do
		[[ -n $target_dir && -d $source_dir ]] || continue

		current_dir=$(find_first_dir "$find_dir" "$target_dir")
		# ③ 命中的旧目录若在其它目标包内部(残留/资源目录): 临时改名让 find 跳过它,
		#    继续找真正的旧包; 否则新包会被放进旧包内部, 随旧包备份一起丢失
		skipped=()
		while [[ -n $current_dir ]]; do
			nested=""
			for other in "$@"; do
				[[ $other == "$target_dir" ]] && continue
				[[ $current_dir == */"$other"/* ]] && { nested=1; break; }
			done
			[[ -n $nested ]] || break
			mv -f "$current_dir" "$current_dir.__skip__"
			skipped+=("$current_dir")
			current_dir=$(find_first_dir "$find_dir" "$target_dir")
		done
		destination_dir=${current_dir:-package/A/$target_dir}

		if [[ -d $current_dir ]]; then
			rm -rf "../$(basename "$current_dir")"
			mv -f "$current_dir" ../
		fi
		mkdir -p "${destination_dir%/*}"
		rm -rf "$destination_dir"
		[[ $source_dir == "$temp_dir" ]] && rm -rf "$temp_dir/.git"
		if mv -f "$source_dir" "$destination_dir"; then
			if [[ -n $current_dir ]]; then
				_printf "$(color cg 替换) $target_dir [ $(color cg ✔) ]"
			else
				_printf "$(color cb 添加) $target_dir [ $(color cb ✔) ]"
			fi
		fi
		# 恢复被跳过的目录: 它还在旧包里面, 之后随旧包一起备份走
		for skipped_dir in "${skipped[@]}"; do
			[[ -d $skipped_dir.__skip__ ]] && mv -f "$skipped_dir.__skip__" "$skipped_dir"
		done
	done < <(printf '%s\n' "${queue[@]}" | sort -t$'\t' -k1,1nr)

	rm -rf "$temp_dir"
}

set_config (){
	cat >.config<<-EOF
		CONFIG_KERNEL_BUILD_USER="win3gp"
		CONFIG_KERNEL_BUILD_DOMAIN="OpenWrt"
		# CONFIG_LUCI_SRCDIET is not set #压缩 Lua 源代码
		# CONFIG_LUCI_JSMIN is not set  #压缩 JavaScript 源代码
		# CONFIG_LUCI_CSSTIDY is not set #压缩 CSS 文件
	EOF
	export DEVICE_NAME="$TARGET_DEVICE"
	case "$TARGET_DEVICE" in
		x86_64)
			cat >>.config<<-EOF
			CONFIG_TARGET_x86=y
			CONFIG_TARGET_x86_64=y
			CONFIG_TARGET_x86_64_DEVICE_generic=y
			CONFIG_TARGET_ROOTFS_PARTSIZE=$PARTSIZE
			CONFIG_TARGET_KERNEL_PARTSIZE=16
			CONFIG_BUILD_NLS=y
			CONFIG_BUILD_PATENTED=y
			CONFIG_TARGET_IMAGES_GZIP=y
			CONFIG_GRUB_IMAGES=y
			CONFIG_GRUB_TIMEOUT="2"
			# CONFIG_GRUB_EFI_IMAGES is not set
			EOF
			lan_ip "192.168.2.150"
			echo "FIRMWARE_TYPE=squashfs-combined" >> $GITHUB_ENV
			add_busybox "lsusb lspci lsscsi lsof"
			add_package "bcm53xx bcm47xx"
			[[ $REPO_BRANCH =~ master|25 ]] || \
			add_package "kmod-r8101 kmod-r8125 kmod-r8126 kmod-r8152 kmod-r8168"
			;;
		r[124]*)
			cat >>.config<<-EOF
			CONFIG_TARGET_rockchip=y
			CONFIG_TARGET_rockchip_armv8=y
			CONFIG_TARGET_ROOTFS_PARTSIZE=$PARTSIZE
			CONFIG_BUILD_NLS=y
			CONFIG_BUILD_PATENTED=y
			CONFIG_DRIVER_11AC_SUPPORT=y
			CONFIG_DRIVER_11N_SUPPORT=y
			CONFIG_DRIVER_11W_SUPPORT=y
			EOF
			case "$TARGET_DEVICE" in
				r1*) echo "CONFIG_TARGET_rockchip_armv8_DEVICE_xunlong_orangepi-$TARGET_DEVICE=y" >>.config ;;
				*) echo "CONFIG_TARGET_rockchip_armv8_DEVICE_friendlyarm_nanopi-$TARGET_DEVICE=y" >>.config ;;
			esac
			lan_ip "192.168.2.1"
			echo "FIRMWARE_TYPE=sysupgrade" >> $GITHUB_ENV
			;;
		360T7|h3c-nx30-pro|xiaomi-ax3000t)
			cat >>.config <<-EOF
			CONFIG_TARGET_mediatek=y
			CONFIG_TARGET_mediatek_filogic=y
			EOF
			case "$TARGET_DEVICE" in
					*360*)
						D_NAME="360T7"
						CONF_ID="qihoo_360t7"
						;;
					*nx30*)
						D_NAME="H3C-NX30-Pro"
						CONF_ID="h3c_magic-nx30-pro"
						;;
					*ax3000t*)
						D_NAME="Xiaomi-AX3000T"
						CONF_ID="xiaomi_mi-router-ax3000t"
						;;
			esac
			echo "CONFIG_TARGET_mediatek_filogic_DEVICE_${CONF_ID}=y" >> .config
			echo "CONFIG_TARGET_mediatek_filogic_DEVICE_${CONF_ID}-nmbm=y" >> .config
			echo "CONFIG_TARGET_mediatek_filogic_DEVICE_${CONF_ID}-stock=y" >> .config
			echo "CONFIG_TARGET_mediatek_filogic_DEVICE_${CONF_ID}-ubootmod=y" >> .config
			lan_ip "192.168.5.1"
			export DEVICE_NAME="$D_NAME"
			echo "FIRMWARE_TYPE=sysupgrade" >> $GITHUB_ENV
			# add_busybox "pkill lsof"
			add_package "luci-app-mesh-node libustream-mbedtls luci-app-nikki luci-app-fchomo luci-i18n-clashoo-zh-cn luci-app-clashoo luci-app-mesh11sd"
			del_package "wpad-basic-mbedtls wpad-openssl libustream-openssl libustream-wolfssl"
			;;
		newifi-d2)
			cat >>.config<<-EOF
			CONFIG_TARGET_ramips=y
			CONFIG_TARGET_ramips_mt7621=y
			CONFIG_TARGET_ramips_mt7621_DEVICE_d-team_newifi-d2=y
			EOF
			lan_ip "192.168.2.1"
			export DEVICE_NAME="Newifi-D2"
			echo "FIRMWARE_TYPE=sysupgrade" >> $GITHUB_ENV
			add_package "automount autosamba luci-app-diskman luci-app-usb-printer luci-app-easymesh"
			;;
		phicomm_k2p)
			cat >>.config<<-EOF
			CONFIG_TARGET_ramips=y
			CONFIG_TARGET_ramips_mt7621=y
			CONFIG_TARGET_ramips_mt7621_DEVICE_phicomm_k2p=y
			EOF
			lan_ip "192.168.1.1"
			export DEVICE_NAME="Phicomm-K2P"
			add_package "luci-app-easymesh"
			echo "FIRMWARE_TYPE=sysupgrade" >> $GITHUB_ENV
			;;
		asus_rt-n16)
			if [[ "${REPO_BRANCH#*-}" = "18.06" ]]; then
				cat >>.config<<-EOF
				CONFIG_TARGET_brcm47xx=y
				CONFIG_TARGET_brcm47xx_mips74k=y
				CONFIG_TARGET_brcm47xx_mips74k_DEVICE_asus_rt-n16=y
				EOF
			else
				cat >>.config<<-EOF
				CONFIG_TARGET_bcm47xx=y
				CONFIG_TARGET_bcm47xx_mips74k=y
				CONFIG_TARGET_bcm47xx_mips74k_DEVICE_asus_rt-n16=y
				EOF
			fi
			lan_ip "192.168.2.130"
			add_package "luci-app-easymesh"
			export DEVICE_NAME="Asus-RT-N16"
			echo "FIRMWARE_TYPE=n16" >> $GITHUB_ENV
			;;
		armvirt-64-default)
			cat >>.config<<-EOF
			CONFIG_TARGET_armvirt=y
			CONFIG_TARGET_armvirt_64=y
			CONFIG_TARGET_armvirt_64_Default=y
			EOF
			lan_ip "192.168.2.110"
			echo "FIRMWARE_TYPE=$TARGET_DEVICE" >> $GITHUB_ENV
			;;
	esac
	[[ $TARGET_DEVICE =~ k2p|d2|nx30|ax3000t ]] || add_package \
		axel automount autosamba diffutils patch luci-app-diskman luci-app-poweroff luci-app-diskman-js \
		luci-app-nlbwmon luci-app-openclash luci-app-passwall2 luci-app-tinynote luci-app-nikki \
		luci-app-uhttpd luci-app-usb-printer luci-app-dockerman luci-app-softwarecenter luci-app-ddns-go \
		luci-app-qbittorrent luci-app-transmission luci-app-aria2 webui-aria2 luci-app-lucky luci-app-miaplus \
		luci-app-watchdog luci-app-fchomo luci-i18n-clashoo-zh-cn luci-app-clashoo #luci-app-deluge

	add_package autocore luci-app-arpbind luci-app-ssr-plus luci-app-passwall \
				luci-app-upnp luci-app-ttyd luci-app-taskplan luci-app-wizard luci-app-tinynote-js \
				default-settings-chn luci-app-package-manager luci-app-filebrowser \
				luci-app-natmap #luci-app-ddnsto

}

deploy_cache() {
	TOOLS_HASH=$(git log --pretty=tformat:"%h" -n1 tools toolchain)
	time=$(TZ=UTC-8 date +%m-%d)
	echo "CACHE_NAME=$REPO-${REPO_BRANCH#*-}-$ARCH-$time-$TOOLS_HASH" >> $GITHUB_ENV
	local CACHE_URL; CACHE_URL=$(grep "$REPO.*$ARCH.*$TOOLS_HASH" <<< "$op_cache")

	if [ -z "$CACHE_URL" ] && [ -n "$old_cache" ]; then
		local url date epoch age
		url=$(grep "$REPO-${REPO_BRANCH#*-}-$ARCH.*" <<< "$op_cache" | tail -n1)
		if [ -n "$url" ]; then
			date=$(echo "$url" | sed -nE 's/.*-([0-9]{2}-[0-9]{2})-[0-9a-f]+-cache\.tzst/\1/p')
			epoch=$(date -d "$(date +%Y)-$date" +%s 2>/dev/null || date -d "$(($(date +%Y)-1))-$date" +%s)
			age=$(( ($(date +%s) - epoch) / 86400 ))
			[ "$age" -lt 30 ] && {
				CACHE_URL=$url
				echo -e "$(color cy "使用${date}缓存")"
			}
		fi
	fi

	if [ -n "$CACHE_URL" ]; then
		echo -e "$(color cy '开始下载缓存')\c"
		begin_time=$(date '+%H:%M:%S')
		if wget -qc -t 3 -O ../openwrt_cache.tzst "$CACHE_URL"; then
			status
			echo -e "$(color cy '部署缓存完成')\c"
			begin_time=$(date '+%H:%M:%S')
			( tar -I unzstd -xf ../openwrt_cache.tzst || tar --zstd -xf ../openwrt_cache.tzst ) && \
			sed -i 's/ $(tool.*\/stamp-compile)//' Makefile
			[ -d staging_dir ]; status
		else
			echo "CACHE_ACTIONS=true" >> $GITHUB_ENV
		fi
	else
		echo "CACHE_ACTIONS=true" >> $GITHUB_ENV
	fi
}

REPO_BRANCH=${REPO_BRANCH/main/master}
REPO_URL="https://github.com/$REPO/$REPO"
config_generate="package/base-files/files/bin/config_generate"
echo "REPO_BRANCH=$REPO_BRANCH" >> $GITHUB_ENV
echo -e "$(color cy "拉取源码 $REPO ${REPO_BRANCH#*-}")\c"
begin_time=$(date '+%H:%M:%S')
git clone -q -b $REPO_BRANCH $REPO_URL openwrt # --depth 1
[[ -d openwrt ]] && cd openwrt || exit
status

hash=$(git rev-parse HEAD)
# [[ $REPO =~ immortalwrt && $REPO_BRANCH =~ 25 && ! $hash =~ ^89dfac4 ]] && git reset --hard 89dfac4

echo -e "$(color cy '更新软件....')\c"
begin_time=$(date '+%H:%M:%S')
./scripts/feeds update -a 1>/dev/null 2>&1
./scripts/feeds install -a 1>/dev/null 2>&1
status
create_directory "package/A"
set_config

del_package "luci-app-filetransfer luci-app-turboacc"
# clone_dir coolsnowwolf/packages ruby rust
clone_dir hong0980/build aria2 axel ddnsto deluge lsscsi libtorrent-rasterbar \
		  luci-app-aria2 luci-app-ddnsto luci-app-deluge luci-app-diskman luci-app-dockerman \
		  luci-app-easymesh luci-app-filebrowser luci-app-miaplus luci-app-poweroff \
		  luci-app-qbittorrent luci-app-softwarecenter luci-app-taskplan luci-app-timedtask \
		  luci-app-tinynote luci-app-transmission luci-app-watchdog luci-app-wizard luci-lib-docker \
		  python-pyasn1 python-pyxdg python-rencode python-setproctitle luci-app-mesh11sd \
		  transmission qBittorrent-static luci-app-diskman-js luci-app-tinynote-js \
		  luci-app-mesh-node luci-app-nikki
clone_dir hong0980/openwrt-natmap luci-app-natmap natmap stuntman

clone_dir sbwml/openwrt_helloworld shadowsocks-rust kcptun
clone_dir dev vernesong/OpenClash luci-app-openclash
clone_dir fw876/helloworld dns2socks-rust lua-neturl luci-app-ssr-plus \
		  shadow-tls shadowsocksr-libev trojan dns2socks dns2tcp mosdns
clone_dir Openwrt-Passwall/openwrt-passwall luci-app-passwall
clone_dir Openwrt-Passwall/openwrt-passwall2 luci-app-passwall2
clone_dir Openwrt-Passwall/openwrt-passwall-packages chinadns-ng geoview simple-obfs \
		  sing-box xray-core
# clone_dir gdy666/luci-app-lucky lucky luci-app-lucky
clone_dir kenzok8/openwrt-clashoo clashoo luci-app-clashoo

clone_dir fcshark-org/openwrt-fchomo luci-app-fchomo mihomo
# git clone -q https://github.com/muink/openwrt-stuntman package/A/stuntman
# git clone -q https://github.com/muink/openwrt-natmapt  package/A/natmapt
# git clone -q https://github.com/muink/luci-app-natmapt package/A/luci-app-natmapt

# clone_dir kiddin9/kwrt-packages ddns-go gecoosac lua-maxminddb
# clone_dir nikkinikki-org/OpenWrt-nikki nikki luci-app-nikki mihomo-alpha mihomo-meta

if [[ $REPO_BRANCH =~ master|23|24|25 ]]; then
	if [[ $REPO =~ openwrt ]]; then
		# del_package "dnsmasq"
		create_directory "package/emortal"
		clone_dir immortalwrt/packages transmission-web-control
		clone_dir "$REPO_BRANCH" immortalwrt/immortalwrt emortal r8152
	else
		sed -i "s/ImmortalWrt/OpenWrt/g" {$config_generate,include/version.mk} || true
	fi
	if [[ $REPO_BRANCH =~ master|25 ]]; then
		create_directory feeds/packages/utils/dockerd/patches
		wget -qO feeds/packages/utils/dockerd/patches/001-fix-copy-binaries.patch \
			https://raw.githubusercontent.com/hong0980/diy/refs/heads/master/001-fix-copy-binaries.patch
		sed -Ei 's/(GO_DEFAULT_VERSION:=).*/\11.27/' feeds/packages/lang/golang/golang-values.mk
	else
		rm -rf feeds/packages/lang/golang
		git clone -q https://github.com/sbwml/packages_lang_golang -b 27.x feeds/packages/lang/golang
	fi
	rm -rf feeds/luci/applications/luci-app-homeproxy 2>/dev/null
	git clone -q https://github.com/immortalwrt/homeproxy feeds/luci/applications/luci-app-homeproxy

	[[ $TARGET_DEVICE =~ k2p|d2 ]] || add_package "luci-app-homeproxy"
	# git_diff "feeds/luci/collections/luci-lib-docker" "feeds/luci/applications/luci-app-dockerman"
fi

color cy "自定义设置.... "
settings="
uci -q set upnpd.config.enabled='0'
uci -q set system.@system[0].hostname='OpenWrt'
uci -q set luci.main.lang='zh_cn'
uci -q set luci.main.mediaurlbase='/luci-static/bootstrap'
uci -q commit
sed -Ei 's/^(root:).*/\1\$5\$920qxtdc.ivTdd2R\$LHAFosdPCdYpPJiNnz3k7i.6VKiPnfFVPvXIj2pQth2:20227:0:99999:7:::/' /etc/shadow
exit 0
"
sed -i '/^exit/d' package/emortal/default-settings/files/99-default-settings-chinese
echo -e "$settings" >> package/emortal/default-settings/files/99-default-settings-chinese
wget -qO package/base-files/files/etc/banner git.io/JoNK8

profile='package/base-files/files/etc/profile.d/apk-cheatsheet.sh'
[ -e "$profile" ] && \
grep -Fq '[ -x /usr/bin/apk ]' "$profile" && sed -i 's|\[ -x /usr/bin/apk \]|false|' "$profile"

sed -i "/listen_https/ {s/^/#/g}" package/*/*/*/files/uhttpd.config
sed -i 's|/bin/login|/bin/login -f root|' feeds/packages/utils/ttyd/files/ttyd.config
REPLACEMENT=$([[ $REPO == openwrt ]] && echo "" || echo "${REPO}/")
sed -i "s|^\(OPENWRT_RELEASE.*%C\)\(.*\)|\1 ${REPLACEMENT}$(TZ=UTC-8 date +%m月%d日)\2|" package/*/*/*/lib/os-release || true

[ -f "package/A/mihomo/Makefile" ] && \
	sed -Ei 's/(PKG_HASH:=).*/\1e3284a44f1052f1c454c90d418faa244516c2470bf232b455ea18fc4f5fa6028/; s/(PKG_VERSION:=).*/\11.19.34/' package/A/mihomo/Makefile

[ -f "feeds/packages/lang/rust/Makefile" ] && \
	sed -i 's/download-ci-llvm=true/download-ci-llvm=false/g' feeds/packages/lang/rust/Makefile

[ -f package/A/lucky/files/luckyuci ] && \
	sed -i '/enabled/s/1/0/' package/A/lucky/files/luckyuci

# [ -f package/A/luci-app-natmapt/Makefile ] && \
# 	sed -i '/LUCI_DEPENDS/ s/$/ +stuntman-client +natmapt-client-script-transmission +natmapt-client-script-deluge +natmapt-notify-script-pushbullet/' package/A/luci-app-natmapt/Makefile

# [ -f package/A/natmapt/Makefile ] && \
# 	sed -Ei '/PROVIDES/a\  USERID:=natmap=761:natmap=761' package/A/natmapt/Makefile

[ -f 'feeds/packages/lang/python/python-typing-extensions/Makefile' ] && \
	sed -Ei 's/(PKG_HASH:=).*/\1dc983d19a509c94dba722ee6abd33940f7c05a89e243c47e907eb4db6f1a43e5/; s/(PKG_VERSION:=).*/\14.16.0/' feeds/packages/lang/python/python-typing-extensions/Makefile

[ -f feeds/packages/net/ariang/Makefile ] && \
	sed -Ei 's/(PKG_HASH:=).*/\1skip/; s/(PKG_VERSION:=).*/\11.3.14/' feeds/packages/net/ariang/Makefile

[ -f feeds/luci/applications/luci-app-transmission/Makefile ] && \
	sed -i 's/transmission-daemon/transmission-daemon +transmission-web-control/' feeds/luci/applications/luci-app-transmission/Makefile

[ -f 'feeds/packages/lang/python/python-mako/Makefile' ] && \
	sed -Ei '{
		/ONLY/ s/^/#/g
		/HOST_BUILD_DEPENDS/i\PYTHON3_PKG_WHEEL_NAME:=mako
	}' feeds/packages/lang/python/python-mako/Makefile

clashoo_Makefile="package/A/clashoo/Makefile"
[ -f "$clashoo_Makefile" ] && {
	new_release="$(sed -nr 's/PKG_RELEASE:=(.*)/\1/p' $clashoo_Makefile)"
	new_version="$(sed -nr 's/PKG_VERSION:=(.*)\$.*/\1/p' $clashoo_Makefile)"
	new_upstream="$(sed -nr 's/PKG_UPSTREAM_VERSION:=(.*)/\1/p' $clashoo_Makefile)"
	wget -qO $clashoo_Makefile https://raw.githubusercontent.com/hong0980/diy/refs/heads/master/clashoo_Makefile
	[ -n "$new_release" ] && \
		sed -Ei "s/(PKG_RELEASE:=).*/\1${new_release}/" $clashoo_Makefile || true
	[ -n "$new_version" ] && [ -n "$new_upstream" ] && \
		sed -Ei "s/(PKG_VERSION:=).*/\1${new_version}${new_upstream}/" $clashoo_Makefile || true
	rm -rf package/A/clashoo/patches
}

for d in package/A/luci-app-openclash  feeds/luci/applications/luci-app-openclash; do
	[ -d "$d" ] || continue
	sed -i "/procd_open_instance \"openclash\"/i\\   command -v yq &>/dev/null && yq -i '.' \"\$CONFIG_FILE\"" "$d/root/etc/init.d/openclash" || true
	sed -Ei "/exit 0/i [ -x /usr/bin/mihomo ] && ln -sf /usr/bin/mihomo /etc/openclash/core/clash_meta" "$d/root/etc/uci-defaults/luci-openclash" || true
done
# sed -i "/VERSION_NUMBER/ s/if.*/if \$(VERSION_NUMBER),\$(VERSION_NUMBER),${REPO_BRANCH#*-}-SNAPSHOT)/" include/version.mk || true

xc=$(find_first_dir "package/A feeds" "qBittorrent-static")
# pkg_version=$(echo $qb_version | cut -d'_' -f1 )
[[ -d $xc ]] && sed -Ei \
		-e "s/(PKG_VERSION:=).*/\15.2.4/" \
		-e "s/(PKG_FULL_VERSION:=).*/\15.2.4_v1.2.20/" \
	$xc/Makefile

find {package/A,feeds/luci/applications}/luci-app-*/po -type d 2>/dev/null | while read p; do
	if [[ -d $p/zh-cn && ! -e $p/zh_Hans ]]; then
		ln -s zh-cn "$p/zh_Hans" 2>/dev/null
	elif [[ -d $p/zh_Hans && ! -e $p/zh-cn ]]; then
		ln -s zh_Hans "$p/zh-cn" 2>/dev/null
	fi
done

sed -Ei '{
	s|../../lang/|$(TOPDIR)/feeds/packages/lang/|;
	s|../../luci.mk|$(TOPDIR)/feeds/luci/luci.mk|;
	s/(^(PKG_HASH|PKG_MD5SUM|HASH|PKG_MIRROR_HASH):=).*/\1skip/;
	s|include ../py(.*).mk|include $(TOPDIR)/feeds/packages/lang/python/py\1.mk|
}' package/A/*/Makefile 2>/dev/null

chmod +x feeds/packages/utils/dockerd/git-short-commit.sh 1>/dev/null 2>&1
[[ "$TARGET_DEVICE" =~ armvirt ]] && sed -i '/qbittorrent/d' .config

if [[ "$VERSION" == 'slim' ]] || [[ "$TARGET_DEVICE" != 'x86_64' ]]; then
	sed -Ei '/dockerman|deluge|aria2|transmission|qbittorrent|softwarecenter|watchdog|ddns|diskman/d' .config
fi
del_package luci-app-openclash

echo -e "$(color cy '更新配置....')\c"
begin_time=$(date '+%H:%M:%S')
make defconfig 1>/dev/null 2>&1
status

LINUX_VERSION=$(sed -nr 's/CONFIG_LINUX_(.*)=y/\1/p' .config | tr '_' '.')
sed -i "/IMG_PREFIX:/ {s/=/=$REPO-${REPO_BRANCH#*-}-$LINUX_VERSION-\$(shell TZ=UTC-8 date +%m%d-%H%M)-/}" include/image.mk
# sed -Ei 's/# (CONFIG_.*_COMPRESS_UPX) is not set/\1=y/' .config && make defconfig 1>/dev/null 2>&1
ARCH=$(sed -nr 's/CONFIG_ARCH="(.*)"/\1/p' .config)

echo "ARCH=$ARCH" >> $GITHUB_ENV
echo "CLEAN=false" >> $GITHUB_ENV
echo "UPLOAD_BIN_DIR=false" >> $GITHUB_ENV
echo "UPLOAD_COWTRANSFER=false" >> $GITHUB_ENV
echo "UPLOAD_WETRANSFER=false" >> $GITHUB_ENV
echo "LINUX_VERSION_ARCH=$LINUX_VERSION-$ARCH" >> $GITHUB_ENV
# echo "PRIORITY_PKG_PATH=package/A/luci-app-clashoo" >> $GITHUB_ENV
# echo "UPLOAD_PACKAGES=false" >> $GITHUB_ENV
# echo "UPLOAD_SYSUPGRADE=false" >> $GITHUB_ENV

deploy_cache
echo -e "$(color cy 当前机型) $(color cb $REPO-${REPO_BRANCH#*-}-$LINUX_VERSION-${DEVICE_NAME})"
echo -e "\e[1;35m脚本运行完成！\e[0m"
