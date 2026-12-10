on toast(msg, sec)
	try
		set lua to "hs.alert.closeAll()"
		if msg is not "" then set lua to lua & "; hs.alert.show([[" & msg & "]], " & sec & ")"
		do shell script "for b in /opt/homebrew/bin/hs /usr/local/bin/hs; do [ -x \"$b\" ] && \"$b\" -c " & quoted form of lua & " >/dev/null 2>&1 && break; done || true"
	end try
end toast

on run
	my toast("正在重启蓝牙服务...", 3)
	try
		do shell script "
for cmd in '/usr/bin/killall -9 BTLEServer' '/usr/bin/pkill -x bluetoothd'; do
	out=$(/usr/bin/sudo -n $cmd 2>&1) || {
		echo \"$out\" | /usr/bin/grep -qiE 'password|密码|not allowed' && exit 42
		true
	}
done"
	on error errMsg number errNum
		if errNum is 42 then
			try
				do shell script "/usr/bin/killall -9 BTLEServer 2>/dev/null || true; /usr/bin/pkill -x bluetoothd || true" with administrator privileges
			on error adminErr number adminNum
				if adminNum is -128 then
					my toast("", 0)
				else
					my toast("蓝牙修复失败", 3)
					display notification ("修复失败: " & adminErr) with title "FixBluetooth"
				end if
				return
			end try
		else
			my toast("蓝牙修复失败", 3)
			display notification ("修复失败: " & errMsg) with title "FixBluetooth"
			return
		end if
	end try

	delay 2
	my toast("蓝牙已重启，按 HHKB 任意键唤醒", 2.5)
	display notification "蓝牙服务已重启，按 HHKB 任意键唤醒" with title "FixBluetooth"
end run
