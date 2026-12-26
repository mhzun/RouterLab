'use strict';
'require view';
'require form';
'require uci';
'require ui';
'require fs';

return view.extend({
	render: function() {
		let m, s, o;

		m = new form.Map('ua2f', _('UA2F 校园网 UA 改写'),
			_('将经过路由器的 HTTP(User-Agent)流量改写,降低校园网对路由器共享的检测。') + '<br/>' +
			_('出厂默认关闭:关闭时完全不占用 CPU/内存。开启后处理 80 端口流量,CPU 会有轻微增加。') + '<br/>' +
			_('修改后请点击下方「应用并重启服务」按钮(此配置不参与 LuCI 通用重载)。'));

		s = m.section(form.NamedSection, 'enabled', 'ua2f', _('服务开关'));
		s.addremove = false;
		o = s.option(form.Flag, 'enabled', _('启用 UA2F'));
		o.rmempty = false;
		o.default = '0';

		s = m.section(form.NamedSection, 'firewall', 'ua2f', _('防火墙处理范围'));
		s.addremove = false;
		o = s.option(form.Flag, 'handle_fw', _('自动维护 iptables 规则(建议开)'));
		o.default = '1';
		o = s.option(form.Flag, 'handle_tls', _('处理 HTTPS(443) 流量(不建议,影响大且多数校园网检测只看 80)'));
		o.default = '0';
		o = s.option(form.Flag, 'handle_intranet', _('处理内网流量(不建议,内网互访无需改写)'));
		o.default = '0';

		o = s.option(form.Button, '_restart', _('服务控制'));
		o.inputtitle = _('应用并重启服务');
		o.inputstyle = 'apply';
		o.onclick = function() {
			return fs.exec('/etc/init.d/ua2f', ['restart']).then(function(res) {
				ui.addNotification(null, E('p', {}, _('UA2F 服务已按当前配置重启。运行状态可用「系统 → 自定义命令」或 SSH 查看。')), 'info');
			}).catch(function(e) {
				ui.addNotification(null, E('p', {}, _('重启失败: ') + (e && e.message ? e.message : e)), 'error');
			});
		};

		return m.render();
	}
});
