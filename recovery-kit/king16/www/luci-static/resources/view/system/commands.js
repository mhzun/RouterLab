'use strict';
'require view';
'require uci';
'require fs';
'require ui';
'require dom';

return view.extend({
	load: function() {
		return uci.load('luci_commands');
	},

	render: function() {
		const cmds = uci.sections('luci_commands', 'command');

		const body = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('自定义命令')),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('点击「运行」执行预置命令,输出显示在按钮下方。'),
				E('br'),
				_('命令定义保存在 /etc/config/luci_commands,需要增删命令时可通过 SSH 编辑该文件。')
			])
		]);

		if (!cmds.length) {
			body.appendChild(E('p', {}, _('尚未定义任何命令。')));
			return body;
		}

		cmds.forEach(function(c, i) {
			const out = E('pre', {
				'style': 'display:none; white-space:pre-wrap; background:#181818; color:#d8d8d8; padding:10px; margin:8px 0; max-height:420px; overflow:auto; border-radius:4px;'
			});

			const btn = E('button', { 'class': 'btn cbi-button cbi-button-action' }, _('运行'));
			btn.addEventListener('click', function(ev) {
				ev.preventDefault();
				btn.disabled = true;
				out.style.display = 'block';
				out.textContent = _('运行中…');
				fs.exec('/bin/sh', ['-c', c.command || ''])
					.then(function(res) {
						let text = '';
						if (res.stdout) text += res.stdout;
						if (res.stderr) text += (text ? '\n--- stderr ---\n' : '') + res.stderr;
						out.textContent = text || _('(无输出)');
					})
					.catch(function(e) {
						out.textContent = _('执行失败') + ': ' + (e && e.message ? e.message : e);
					})
					.finally(function() {
						btn.disabled = false;
					});
			});

			body.appendChild(E('div', { 'class': 'cbi-section', 'style': 'margin-bottom:12px' }, [
				E('h3', {}, c.name || _('命令') + ' ' + (i + 1)),
				c.description ? E('div', { 'class': 'cbi-value-description' }, c.description) : E([]),
				E('code', { 'style': 'display:block; margin:4px 0; opacity:.8;' }, '$ ' + (c.command || '')),
				btn,
				out
			]));
		});

		return body;
	}
});
