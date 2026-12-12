(function () {
  'use strict';

  var updateVisibility = function () {};

  function create() {
    var node = document.createElement('div');
    node.className = 'vault-panel';
    var bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.workbenchVault;
    node.innerHTML = `
      <div class="vault-header">
        <div class="row">
          <button type="button" class="btn primary" data-operation="unlock">解锁账号库</button>
          <button type="button" class="btn primary" data-operation="new" hidden>新增账号</button>
          <button type="button" class="btn" data-operation="list" hidden>刷新列表</button>
          <button type="button" class="btn" data-operation="lock" hidden>锁定</button>
        </div>
        <a class="btn" data-operation="openVerifier" href="https://basetoolbox.com/zh/2fa/" target="_blank" rel="noopener noreferrer">网页版验证器</a>
      </div>
      <section class="card" data-locked>
        <h3>本机账号库</h3>
        <p class="line" data-lock-copy>解锁后可管理账号、密码和两步验证码。</p>
      </section>
      <div class="vault-layout" data-accounts hidden>
        <section class="card" aria-label="账号列表">
          <h3>账号</h3>
          <div data-list></div>
        </section>
        <section class="card" data-account-detail>
          <div class="vault-header">
            <h3 data-account-name></h3>
            <button type="button" class="btn" data-operation="edit">编辑</button>
          </div>
          <div data-keychain-permission hidden>
            <p class="note">macOS 尚未授权当前版本访问这条记录。点击下方按钮，在系统窗口中授权。</p>
            <button type="button" class="btn primary" data-operation="authorizeAccount">授权访问</button>
          </div>
          <div data-authorized>
            <div class="kv"><span>登录账号</span><span class="vault-account-text" data-username></span></div>
            <div class="kv"><span>状态</span><span class="vault-account-text" data-account-status></span></div>
            <div class="kv"><span>密码</span><span class="vault-account-text" data-password></span></div>
            <div class="kv"><span>2FA</span><span class="badge" data-totp></span></div>
            <div class="kv" data-code-row hidden>
              <span>当前验证码</span>
              <strong class="vault-code" data-code></strong>
              <span class="sub" data-countdown></span>
            </div>
            <div class="vault-actions">
              <button type="button" class="btn" data-operation="copyUsername">复制账号</button>
              <button type="button" class="btn" data-operation="revealPassword" aria-pressed="false">显示密码</button>
              <button type="button" class="btn" data-operation="copyPassword">复制密码</button>
              <button type="button" class="btn primary" data-operation="code">显示验证码</button>
              <button type="button" class="btn" data-operation="copyCode">复制验证码</button>
              <button type="button" class="btn" data-operation="remove">删除账号</button>
            </div>
            <div class="vault-actions" data-delete-confirmation hidden>
              <span>删除此账号的登录信息和 2FA 设置？</span>
              <button type="button" class="btn" data-operation="cancelDelete">取消</button>
              <button type="button" class="btn primary" data-operation="delete">确认删除</button>
            </div>
          </div>
        </section>
      </div>
      <form class="card" data-editor autocomplete="off" hidden>
        <div class="vault-header">
          <h3 data-editor-title></h3>
          <button type="button" class="btn" data-operation="cancel">返回</button>
        </div>
        <div class="vault-fields">
          <label>平台或名称<input name="name" class="input" type="text" required maxlength="160"></label>
          <label>登录账号<input name="username" class="input" type="text" required maxlength="320" autocomplete="off" spellcheck="false"></label>
          <label>状态<input name="status" class="input" type="text" maxlength="80" placeholder="例如 Free、Plus、封禁（可留空）"></label>
          <label>密码<input name="password" class="input" type="password" maxlength="4096" autocomplete="new-password"></label>
          <label>2FA 设置<input name="totpSetup" class="input" type="password" maxlength="8192" autocomplete="new-password" placeholder="Base32 设置密钥或 otpauth 链接"></label>
          <label class="row" data-remove-password hidden><input type="checkbox" name="removePassword">清除已保存的密码</label>
          <label class="row" data-remove-totp hidden><input type="checkbox" name="removeTOTP">移除已保存的 2FA</label>
        </div>
        <p class="note">启用 2FA 时请填设置密钥、链接或导入二维码。当前的六位验证码会随时间更新。</p>
        <div class="vault-actions">
          <button type="button" class="btn" data-operation="scanQR">导入二维码图片</button>
          <button type="submit" class="btn primary">保存到钥匙串</button>
        </div>
      </form>
      <p class="note" data-status role="status"></p>`;

    var get = function (selector) { return node.querySelector(selector); };
    var operation = function (name) { return get('[data-operation="' + name + '"]'); };
    var editor = get('[data-editor]');
    var form = editor.elements;
    var list = get('[data-list]');
    var status = get('[data-status]');
    var accounts = [];
    var current = null;
    var editing = null;
    var expiresAt = 0;
    var expiryTimer = 0;
    var codeTimer = 0;
    var passwordTimer = 0;
    var busy = false;
    var generation = 0;
    var codeRequest = 0;
    var passwordRequest = 0;
    var visible = false;

    operation('unlock').hidden = !bridge;
    if (!bridge) {
      get('[data-lock-copy]').textContent = '请在 Workbench.app 中打开账号管理，以使用 macOS 钥匙串。';
    }

    function send(action, payload) {
      return bridge.postMessage({ action: action, payload: payload || {} });
    }

    function feedback(message) { status.textContent = message; }

    function clearCode() {
      codeRequest++;
      window.clearInterval(codeTimer);
      codeTimer = 0;
      get('[data-code-row]').hidden = true;
      get('[data-code]').textContent = '';
      get('[data-countdown]').textContent = '';
    }

    function hidePassword() {
      passwordRequest++;
      window.clearTimeout(passwordTimer);
      var button = operation('revealPassword');
      button.textContent = '显示密码';
      button.setAttribute('aria-pressed', 'false');
      get('[data-password]').textContent = current ? (current.hasPassword ? '••••••••' : '未保存') : '';
    }

    function lock(message) {
      if (!bridge || (!expiresAt && !busy)) return;
      generation++;
      expiresAt = 0;
      busy = false;
      node.setAttribute('aria-busy', 'false');
      window.clearTimeout(expiryTimer);
      clearCode();
      accounts = [];
      current = null;
      hidePassword();
      editing = null;
      editor.reset();
      editor.hidden = true;
      list.replaceChildren();
      get('[data-username]').textContent = '';
      get('[data-account-status]').textContent = '';
      get('[data-account-name]').textContent = '';
      get('[data-totp]').textContent = '';
      get('[data-delete-confirmation]').hidden = true;
      get('[data-accounts]').hidden = true;
      get('[data-locked]').hidden = false;
      operation('unlock').hidden = false;
      ['new', 'list', 'lock'].forEach(function (name) { operation(name).hidden = true; });
      feedback(message || '');
      send('lock').catch(function () {});
    }
    updateVisibility = function (isVisible) {
      if (visible === isVisible) return;
      visible = isVisible;
      if (!visible) {
        clearCode();
        hidePassword();
        if (!editor.hidden) closeEditor();
      } else if (expiresAt && expiresAt * 1000 <= Date.now()) {
        lock('账号库已自动锁定。');
      } else {
        loadCode();
      }
    };
    window.addEventListener('blur', hidePassword);

    async function run(action, payload, onSuccess) {
      if (!bridge || busy) return;
      var checkpoint = generation;
      busy = true;
      node.setAttribute('aria-busy', 'true');
      try {
        var result = await send(action, payload);
        if (generation === checkpoint) onSuccess(result);
      } catch (error) {
        if (generation === checkpoint) {
          var message = (error && error.message) || String(error);
          if (message.includes('已锁定')) lock(message);
          else feedback(message);
        }
      } finally {
        if (generation === checkpoint) {
          busy = false;
          node.setAttribute('aria-busy', 'false');
        }
      }
    }

    function select(account) {
      current = account || null;
      clearCode();
      hidePassword();
      get('[data-account-detail]').hidden = !account;
      get('[data-delete-confirmation]').hidden = true;
      list.querySelectorAll('button').forEach(function (button) {
        var selected = account && button.dataset.account === account.id;
        button.setAttribute('aria-pressed', String(Boolean(selected)));
        button.classList.toggle('active', Boolean(selected));
      });
      if (!account) return;
      var needsAuthorization = account.needsAuthorization === true;
      get('[data-account-name]').textContent = account.name;
      get('[data-keychain-permission]').hidden = !needsAuthorization;
      get('[data-authorized]').hidden = needsAuthorization;
      operation('edit').hidden = needsAuthorization;
      get('[data-username]').textContent = account.username || '';
      get('[data-account-status]').textContent = account.status || '未填写';
      get('[data-totp]').textContent = account.hasTOTP ? '已配置 · 本机生成' : '未配置';
      operation('revealPassword').hidden = !account.hasPassword;
      operation('copyPassword').hidden = !account.hasPassword;
      operation('code').hidden = !account.hasTOTP;
      operation('copyCode').hidden = !account.hasTOTP;
      loadCode();
    }

    function updateList(newAccounts, preferred) {
      accounts = newAccounts;
      list.replaceChildren();
      if (!accounts.length) {
        var empty = document.createElement('p');
        empty.className = 'note';
        empty.textContent = '暂无账号。点击「新增账号」开始。';
        list.appendChild(empty);
      }
      accounts.forEach(function (account) {
        var button = document.createElement('button');
        button.className = 'vault-option';
        button.type = 'button';
        button.dataset.account = account.id;
        var name = document.createElement('strong');
        name.textContent = account.name;
        var username = document.createElement('small');
        username.textContent = account.needsAuthorization ? '需授权读取' :
          (account.status ? account.username + ' · ' + account.status : account.username);
        button.append(name, username);
        list.appendChild(button);
      });
      select(accounts.find(function (item) { return item.id === preferred; }) || accounts[0]);
    }

    function upsert(account) {
      var updated = accounts.filter(function (item) { return item.id !== account.id; }).concat(account);
      updated.sort(function (a, b) {
        return Number(Boolean(a.needsAuthorization)) - Number(Boolean(b.needsAuthorization)) || a.name.localeCompare(b.name);
      });
      updateList(updated, account.id);
    }

    function openEditor(account) {
      editing = account || null;
      clearCode();
      hidePassword();
      editor.reset();
      get('[data-editor-title]').textContent = account ? '编辑账号' : '新增账号';
      form.name.value = account ? account.name : '';
      form.username.value = account ? account.username : '';
      form.status.value = account ? account.status || '' : '';
      form.password.placeholder = account && account.hasPassword ? '留空保留已保存的密码' : '可留空';
      form.totpSetup.placeholder = account && account.hasTOTP ? '留空保留已保存的 2FA' : 'Base32 设置密钥或 otpauth 链接';
      get('[data-remove-password]').hidden = !account || !account.hasPassword;
      get('[data-remove-totp]').hidden = !account || !account.hasTOTP;
      get('[data-accounts]').hidden = true;
      editor.hidden = false;
      form.name.focus();
    }

    function closeEditor() {
      editing = null;
      editor.reset();
      editor.hidden = true;
      get('[data-accounts]').hidden = false;
    }

    function showCode(result) {
      clearCode();
      if (!visible || !editor.hidden || !current || !current.hasTOTP) return;
      get('[data-code-row]').hidden = false;
      get('[data-code]').textContent = result.code;
      function tick() {
        var remaining = Math.ceil(result.expiresAt - Date.now() / 1000);
        if (remaining > 0) {
          get('[data-countdown]').textContent = remaining + ' 秒后更新';
        } else {
          get('[data-code]').textContent = '—';
          get('[data-countdown]').textContent = '正在更新';
          window.clearInterval(codeTimer);
          loadCode();
        }
      }
      codeTimer = window.setInterval(tick, 250);
      tick();
    }

    async function loadCode() {
      if (!visible || !bridge || !expiresAt || !editor.hidden || !current || !current.hasTOTP) return;
      var request = ++codeRequest;
      try {
        var result = await send('code', { id: current.id });
        if (request === codeRequest) showCode(result);
      } catch (error) {
        if (request !== codeRequest) return;
        clearCode();
        var message = (error && error.message) || String(error);
        if (message.includes('已锁定')) lock(message);
        else feedback(message);
      }
    }

    editor.addEventListener('submit', function (event) {
      event.preventDefault();
      if (!expiresAt || busy) return;
      var payload = {
        name: form.name.value, username: form.username.value, status: form.status.value, password: form.password.value,
        totpSetup: form.totpSetup.value, removePassword: form.removePassword.checked, removeTOTP: form.removeTOTP.checked
      };
      if (editing) { payload.id = editing.id; payload.revision = editing.revision; }
      run('save', payload, function (saved) {
        closeEditor();
        upsert(saved);
        feedback('账号已保存到钥匙串。');
      });
    });

    node.addEventListener('click', function (event) {
      var button = event.target.closest('[data-operation], [data-account]');
      if (!button) return;
      var action = button.dataset.operation;
      if (action === 'openVerifier') {
        if (!bridge) return;
        event.preventDefault();
        send(action).catch(function (error) { feedback((error && error.message) || String(error)); });
        return;
      }
      event.preventDefault();
      if (action === 'lock') { lock('账号库已锁定。'); return; }
      if (busy) return;
      feedback('');
      if (action === 'unlock') {
        feedback('请在 macOS 的验证窗口完成解锁。');
        run('unlock', null, function (result) {
          expiresAt = result.expiresAt;
          expiryTimer = window.setTimeout(function () { lock('账号库已自动锁定。'); }, Math.max(0, expiresAt * 1000 - Date.now()));
          get('[data-locked]').hidden = true;
          get('[data-accounts]').hidden = false;
          operation('unlock').hidden = true;
          ['new', 'list', 'lock'].forEach(function (name) { operation(name).hidden = false; });
          updateList(result.accounts);
          feedback('');
        });
        return;
      }
      if (!expiresAt) return;
      if (button.dataset.account) {
        select(accounts.find(function (item) { return item.id === button.dataset.account; }));
      } else if (action === 'authorizeAccount' && current && current.needsAuthorization) {
        run(action, { id: current.id }, function (authorized) {
          upsert(authorized);
          feedback('当前解锁期间可查看这个账号。');
        });
      } else if (action === 'new' || action === 'edit') {
        openEditor(action === 'edit' ? current : null);
      } else if (action === 'cancel') {
        closeEditor();
        loadCode();
      } else if (action === 'list') {
        closeEditor();
        var selectedId = current && current.id;
        run('list', null, function (result) { updateList(result, selectedId); });
      } else if (action === 'scanQR') {
        run(action, null, function (setup) {
          if (setup && !editor.hidden) { form.totpSetup.value = setup; form.removeTOTP.checked = false; feedback('已读取二维码，保存后生效。'); }
        });
      } else if (action === 'remove' || action === 'cancelDelete') {
        get('[data-delete-confirmation]').hidden = action !== 'remove';
      } else if (action === 'code') {
        loadCode();
      } else if (action === 'revealPassword' && current) {
        if (button.getAttribute('aria-pressed') === 'true') { hidePassword(); return; }
        var request = ++passwordRequest;
        run(action, { id: current.id }, function (result) {
          if (!visible || request !== passwordRequest) return;
          get('[data-password]').textContent = result.password;
          button.textContent = '隐藏密码';
          button.setAttribute('aria-pressed', 'true');
          passwordTimer = window.setTimeout(hidePassword, 15000);
        });
      } else if (current) {
        var id = current.id;
        var revision = current.revision;
        run(action, { id: id, revision: revision }, function (result) {
          if (action === 'delete') {
            updateList(accounts.filter(function (account) { return account.id !== id; }));
            feedback('账号已从钥匙串删除。');
          } else if (action === 'copyCode') {
            showCode(result);
            feedback('已复制当前验证码。');
          } else {
            feedback(action === 'copyPassword' ? '已复制密码。' : '已复制登录账号。');
          }
        });
      }
    });
    return node;
  }

  window.WB_ACCOUNTS = { create: create, setVisible: function (visible) { updateVisibility(visible); } };
})();
