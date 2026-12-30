'use strict';
'require view';
'require fs';
'require form';
'require ui';

function parseJson(res) {
	if (!res || !res.stdout) {
		throw new Error((res && res.stderr) ? res.stderr.trim() : _('Empty response from mywrt-ota'));
	}
	var data = JSON.parse(res.stdout);
	if (!data.ok) {
		throw new Error(data.error || _('Operation failed'));
	}
	return data;
}

return view.extend({
	load: function() {
		return fs.exec('/usr/bin/mywrt-ota', ['status', '--json'])
			.then(parseJson)
			.catch(function(err) {
				return { error: err.message };
			});
	},

	render: function(statusData) {
		var statusBox = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('当前系统信息')),
			E('div', { 'id': 'mywrt-ota-status', 'class': 'cbi-section-descr' },
				statusData.error ? _('读取失败：') + statusData.error :
				E('table', { 'class': 'table' }, [
					E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left', 'width': '25%' }, _('当前固件版本')),
						E('td', { 'class': 'td left' }, statusData.version || '-')
					]),
					E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left' }, _('上游 Tag / Commit')),
						E('td', { 'class': 'td left' }, (statusData.upstream_tag || '-') + ' (' + (statusData.upstream_commit || '-') + ')')
					]),
					E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left' }, _('构建时间')),
						E('td', { 'class': 'td left' }, statusData.build_date || '-')
					]),
					E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left' }, _('更新仓库')),
						E('td', { 'class': 'td left' }, statusData.repo || '-')
					]),
					E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left' }, _('分区指纹')),
						E('td', { 'class': 'td left' }, 'boot=' + (statusData.kernel_partsize_mb || '?') + 'MB, rootfs=' + (statusData.rootfs_partsize_mb || '?') + 'MB')
					])
				])
			)
		]);

		var resultBox = E('div', { 'id': 'mywrt-ota-result', 'class': 'cbi-section-descr', 'style': 'margin-top:12px;' },
			_('点击「检查更新」读取 GitHub Release 的 version.json。'));

		var upgradeBtn = E('button', {
			'class': 'cbi-button cbi-button-apply',
			'disabled': true,
			'click': function() {
				ui.showModal(_('确认升级'), [
					E('p', {}, _('将依次执行：下载固件 → SHA256 与 gzip 校验 → 分区指纹校验 → 备份配置 → 执行 sysupgrade（保留配置及数据分区）。')),
					E('div', { 'class': 'right' }, [
						E('button', { 'class': 'cbi-button', 'click': ui.hideModal }, _('取消')),
						' ',
						E('button', {
							'class': 'cbi-button cbi-button-negative',
							'click': function() {
								ui.hideModal();
								resultBox.textContent = _('正在下载、校验并备份配置，请勿关闭页面…');
								upgradeBtn.disabled = true;
								fs.exec('/usr/bin/mywrt-ota', ['prepare', '--json'])
									.then(parseJson)
									.then(function(prep) {
										resultBox.textContent = _('校验与备份完成（') + prep.backup + _('），正在触发重启升级…');
										return fs.exec('/usr/bin/mywrt-ota', ['apply', '--json']).then(parseJson);
									})
									.then(function() {
										ui.showModal(_('升级已启动'), [
											E('p', {}, _('路由器将在 2 秒后开始刷写并重启，请等待 1–3 分钟后刷新页面。'))
										]);
									})
									.catch(function(err) {
										resultBox.textContent = _('升级中止：') + err.message;
										upgradeBtn.disabled = false;
									});
							}
						}, _('确认开始升级'))
					])
				]);
			}
		}, _('下载并升级'));

		var checkBtn = E('button', {
			'class': 'cbi-button cbi-button-action',
			'click': function() {
				checkBtn.disabled = true;
				upgradeBtn.disabled = true;
				resultBox.textContent = _('正在检查最新 Release…');
				fs.exec('/usr/bin/mywrt-ota', ['check', '--json'])
					.then(parseJson)
					.then(function(info) {
						checkBtn.disabled = false;
						resultBox.innerHTML = '';
						resultBox.appendChild(E('div', {}, [
							E('p', {}, E('strong', {}, info.has_update ? _('发现新版本：') + info.remote_version : _('当前已是最新版本：') + info.remote_version)),
							E('p', {}, _('上游 Tag：') + info.upstream_tag + ' | ' + _('构建时间：') + info.build_date),
							E('p', {}, _('分区校验：') + (info.partition_safe ? '✓ ' : '✗ ') + info.partition_message)
						]));
						upgradeBtn.disabled = !(info.has_update && info.partition_safe);
					})
					.catch(function(err) {
						checkBtn.disabled = false;
						resultBox.textContent = _('检查失败：') + err.message;
					});
			}
		}, _('检查更新'));

		var actionBox = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('在线升级')),
			E('div', {}, [checkBtn, ' ', upgradeBtn]),
			resultBox
		]);

		var m = new form.Map('mywrt_ota', _('在线更新设置'),
			_('配置后请先点击「保存并应用」，再执行检查更新。'));
		var s = m.section(form.NamedSection, 'main', 'main', _('仓库与安全选项'));
		var o;

		o = s.option(form.Value, 'repo', _('GitHub 仓库（owner/repo）'));
		o.placeholder = 'username/immortalwrt-n5105';
		o.rmempty = true;

		o = s.option(form.Value, 'proxy_prefix', _('下载加速前缀（可选）'));
		o.placeholder = 'https://mirror.example.com/';
		o.rmempty = true;

		o = s.option(form.Value, 'github_token', _('GitHub 只读 Token（仅私有仓库）'));
		o.password = true;
		o.rmempty = true;

		o = s.option(form.Value, 'backup_dir', _('升级前配置备份目录'));
		o.default = '/mnt/data/backups';
		o.rmempty = false;

		o = s.option(form.Flag, 'strict_partsize', _('强制校验分区尺寸指纹'));
		o.default = '1';
		o.rmempty = false;

		return m.render().then(function(mapEl) {
			return E('div', {}, [statusBox, actionBox, mapEl]);
		});
	}
});
