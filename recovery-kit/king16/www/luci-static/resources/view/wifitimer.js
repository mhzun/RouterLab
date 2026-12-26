'use strict';
'require view';
'require fs';
'require ui';

const CRON = '/etc/crontabs/root';
const MARK_DOWN = '/sbin/wifi down';
const MARK_UP = '/sbin/wifi up';
const DAYS = [
	{ v: 1, l: '周一' }, { v: 2, l: '周二' }, { v: 3, l: '周三' },
	{ v: 4, l: '周四' }, { v: 5, l: '周五' }, { v: 6, l: '周六' }, { v: 0, l: '周日' }
];

function pad(n) { return (n < 10 ? '0' : '') + n; }

return view.extend({
	load: function() {
		return fs.read(CRON).then(function(r) { return r || ''; }, function() { return ''; });
	},

	render: function(data) {
		const lines = (data || '').split('\n').filter(function(l) { return l.trim() !== ''; });
		const wifiDown = lines.find(function(l) { return l.indexOf(MARK_DOWN) !== -1; });
		const wifiUp = lines.find(function(l) { return l.indexOf(MARK_UP) !== -1; });
		const others = lines.filter(function(l) { return l.indexOf(MARK_DOWN) === -1 && l.indexOf(MARK_UP) === -1; });

		let enabled = !!(wifiDown && wifiUp);
		let offH = '23', offM = '30', onH = '06', onM = '30';
		let nights = [0, 1, 2, 3, 4];

		if (wifiDown) {
			const m = wifiDown.match(/^(\d+)\s+(\d+)\s+\*\s+\*\s+([0-7,]+)/);
			if (m) { offM = pad(+m[1]); offH = pad(+m[2]); nights = m[3].split(',').map(Number); }
		}
		if (wifiUp) {
			const m = wifiUp.match(/^(\d+)\s+(\d+)\s+\*\s+\*\s+([0-7,]+)/);
			if (m) { onM = pad(+m[1]); onH = pad(+m[2]); }
		}

		const root = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('WiFi 定时开关')),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('在所选「夜晚」的关闭时间断开无线,次日开启时间自动恢复(跨越午夜自动处理)。') + '<br/>' +
				_('其他定时任务(如 NTP 校时)会原样保留。此设置对所有连接该路由器的设备生效。')
			])
		]);

		const chkOn = E('input', { 'type': 'checkbox', 'id': 'wt-enabled' });
		if (enabled) chkOn.checked = true;

		const inOff = E('input', { 'type': 'text', 'id': 'wt-off', 'value': offH + ':' + offM, 'placeholder': '23:30', 'style': 'width:80px' });
		const inOn  = E('input', { 'type': 'text', 'id': 'wt-on',  'value': onH + ':' + onM,  'placeholder': '06:30', 'style': 'width:80px' });

		const dayBox = E('div', {}, DAYS.map(function(d) {
			const c = E('input', { 'type': 'checkbox', 'style': 'margin-right:4px', 'data-day': d.v });
			if (nights.indexOf(d.v) !== -1) c.checked = true;
			return E('label', { 'style': 'margin-right:14px; white-space:nowrap' }, [c, d.l]);
		}));

		const status = E('pre', { 'style': 'white-space:pre-wrap; background:#181818; color:#d8d8d8; padding:10px; border-radius:4px; margin-top:10px' },
			enabled ? ('当前已启用:\n' + (wifiDown || '') + '\n' + (wifiUp || '')) : _('当前未启用 WiFi 定时。'));

		const applyBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'click': ui.createHandlerFn(function() {
				const daysSel = Array.prototype.map.call(dayBox.querySelectorAll('input:checked'), function(x) { return +x.getAttribute('data-day'); });
				const offV = inOff.value.trim(), onV = inOn.value.trim();
				if (!/^\d{1,2}:\d{2}$/.test(offV) || !/^\d{1,2}:\d{2}$/.test(onV)) {
					ui.addNotification(null, E('p', {}, _('时间格式应为 HH:MM')), 'error');
					return;
				}
				const t = offV.split(':'), t2 = onV.split(':');
				const downDays = daysSel.slice().sort(function(a, b) { return a - b; });
				const upDays = downDays.map(function(d) { return (d + 1) % 7; }).sort(function(a, b) { return a - b; });
				const nl = others.slice();
				if (chkOn.checked && downDays.length) {
					nl.push(t[1] + ' ' + t[0] + ' * * ' + downDays.join(',') + ' ' + MARK_DOWN);
					nl.push(t2[1] + ' ' + t2[0] + ' * * ' + upDays.join(',') + ' ' + MARK_UP);
				}
				return fs.write(CRON, nl.join('\n') + '\n')
					.then(function() { return fs.exec('/etc/init.d/cron', ['restart']); })
					.then(function() {
						ui.addNotification(null, E('p', {}, _('已保存并重启 cron,定时立即生效。')), 'info');
						status.textContent = chkOn.checked && downDays.length ?
							('当前已启用:\n' + nl.filter(function(l) { return l.indexOf('/sbin/wifi') !== -1; }).join('\n')) :
							_('当前未启用 WiFi 定时。');
					})
					.catch(function(e) {
						ui.addNotification(null, E('p', {}, _('保存失败: ') + (e && e.message ? e.message : e)), 'error');
					});
			})
		}, _('保存并生效'));

		const stopBtn = E('button', {
			'class': 'btn cbi-button cbi-button-negative',
			'click': ui.createHandlerFn(function() {
				return fs.write(CRON, others.join('\n') + '\n')
					.then(function() { return fs.exec('/etc/init.d/cron', ['restart']); })
					.then(function() {
						ui.addNotification(null, E('p', {}, _('已停用 WiFi 定时(其他定时任务保留)。')), 'info');
						chkOn.checked = false;
						status.textContent = _('当前未启用 WiFi 定时。');
					});
			})
		}, _('停用定时'));

		root.appendChild(E('div', { 'class': 'cbi-section' }, [
			E('div', { 'style': 'margin-bottom:10px' }, [chkOn, E('label', { 'for': 'wt-enabled', 'style': 'margin-left:6px' }, _('启用 WiFi 定时开关'))]),
			E('div', { 'style': 'margin-bottom:8px' }, [
				E('label', { 'style': 'margin-right:8px' }, _('关闭时间: ')), inOff,
				E('label', { 'style': 'margin:0 8px 0 20px' }, _('开启时间: ')), inOn
			]),
			E('div', { 'style': 'margin-bottom:8px' }, [
				E('label', { 'style': 'display:block; margin-bottom:6px' }, _('在这些夜晚关闭(次日早上自动恢复):')),
				dayBox
			]),
			E('div', { 'style': 'margin:12px 0' }, [applyBtn, E('span', { 'style': 'width:12px; display:inline-block' }), stopBtn]),
			status
		]));

		return root;
	}
});
