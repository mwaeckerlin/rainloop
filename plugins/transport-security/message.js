(rl => {
	if (!rl) {
		return;
	}

	const BANNER_ID = 'transport-security-banner';

	// Describe the last connection to the receiving mail server.
	// Modern TLS needs no warning; absent metadata leaves it unknown.
	const classify = raw => {
		const v = (raw || '').trim();
		if (!v) {
			return { level: 'weak',
				text: '⚠ Transport encryption information is unavailable.' };
		}
		if ('none' === v.toLowerCase()) {
			return { level: 'insecure',
				text: '⚠ The connection to this mail server was unencrypted.' };
		}
		const m = v.match(/TLSv([0-9.]+)/i);
		if (m && parseFloat(m[1]) < 1.2) {
			return { level: 'weak',
				text: '⚠ The last connection to this mail server used an obsolete TLS version: ' + v };
		}
		return null;
	};

	const removeBanner = root =>
		(root.querySelector ? root : document)
			.querySelector('#' + BANNER_ID)?.remove();

	const showBanner = (root, info) => {
		const host = root.querySelector ? root : document.body;
		removeBanner(host);
		if (!info) {
			return;
		}
		const el = document.createElement('div');
		el.id = BANNER_ID;
		el.className = 'transport-security transport-' + info.level;
		el.setAttribute('role', 'alert');
		el.textContent = info.text;
		host.prepend(el);
	};

	addEventListener('rl-view-model.create', e => {
		const view = e.detail;
		if (!view || 'MailMessageView' !== view.viewModelTemplateID) {
			return;
		}
		const root = view.viewModelDom || document;
		if (!view.message || !view.message.subscribe) {
			return;
		}
		let requestVersion = 0;
		view.message.subscribe(msg => {
			const version = ++requestVersion;
			removeBanner(root);
			if (!msg) {
				return;
			}
			const folder = msg.folder,
				uid = ('function' === typeof msg.uid) ? msg.uid() : msg.uid;
			rl.pluginRemoteRequest((iError, oData) => {
				if (version !== requestVersion || iError || !oData || !oData.Result) {
					return;
				}
				showBanner(root, classify(oData.Result.value));
			}, 'TransportSecurity', { Folder: folder, Uid: uid });
		});
	});
})(window.rl);
