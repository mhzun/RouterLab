'use strict';
'require view';
'require form';
'require uci';

return view.extend({
	render: function() {
		let m, s, o;

		m = new form.Map('network', _('WAN 伪装设置'),
			_('修改 WAN 口在校园网侧暴露的身份(MAC / DHCP 主机名 / ClientID / VendorClass)。') + '<br />' +
			_('保存并应用后 WAN 将重新获取 DHCP,校园网认证可能需要重新登录。') + '<br />' +
			_('保持伪装一致:clientid 通常应为 01 + 新 MAC(去掉冒号)。'));

		s = m.section(form.NamedSection, 'wan', 'interface', _('wan 接口身份'));
		s.addremove = false;

		o = s.option(form.Value, 'macaddr', _('MAC 地址'));
		o.datatype = 'macaddr';
		o.rmempty = false;

		o = s.option(form.Value, 'hostname', _('DHCP 主机名'));
		o.placeholder = '你的手机型号';
		o.rmempty = true;

		o = s.option(form.Value, 'clientid', _('DHCP ClientID'));
		o.placeholder = '<CLIENT-ID-REDACTED>';
		o.rmempty = true;

		o = s.option(form.Value, 'vendorclass', _('Vendor Class'));
		o.placeholder = 'MSFT 5.0';
		o.rmempty = true;

		return m.render();
	}
});
