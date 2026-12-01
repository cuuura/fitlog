import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_providers.dart';
import '../../core/api/dto.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../l10n/gen/app_localizations.dart';
import '../auth/login_page.dart' show isValidPassword, isValidUsername;

/// 검색어별 계정 목록(최신 가입 순). 바꾼 뒤에는 invalidate 한다.
final adminUsersProvider = FutureProvider.autoDispose.family<List<AdminUser>, String>(
  (ref, query) => ref.watch(apiClientProvider).adminListUsers(query: query),
);

/// 이 폭 이상이면 표, 아니면 목록.
const adminWideBreakpoint = 800.0;

enum _Act { edit, reset, toggleDisabled, toggleAdmin, delete }

String _nameOf(AdminUser u) => (u.displayName?.trim().isNotEmpty ?? false) ? u.displayName!.trim() : u.loginName;

String _fmt(DateTime? d) {
  if (d == null) return '';
  final t = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

String _fmtDate(DateTime? d) => d == null ? '' : _fmt(d).substring(0, 10);

/// 관리자 API 실패를 문구로.
String _adminError(AppLocalizations l, Object e) {
  if (e is ApiException) {
    if (e.statusCode == 409) return l.adminErrTaken;
    if (e.statusCode == 400 && e.field == 'username') return l.adminErrUsername;
    if (e.statusCode == 400 && e.field == 'password') return l.adminErrPassword;
    if (e.statusCode == 403) return l.adminForbidden;
  }
  return l.adminErrFailed;
}

class AdminPage extends ConsumerStatefulWidget {
  const AdminPage({super.key});

  @override
  ConsumerState<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends ConsumerState<AdminPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  void _refresh() => ref.invalidate(adminUsersProvider);

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _run(Future<void> Function() f, String done) async {
    final l = AppLocalizations.of(context);
    try {
      await f();
      _refresh();
      _snack(done);
    } catch (e) {
      _snack(_adminError(l, e));
    }
  }

  Future<void> _showTemporary(AdminCredential c) {
    final l = AppLocalizations.of(context);
    return confirmAction(
      context,
      title: l.adminTempTitle,
      content: _TempPasswordBody(user: c.user, password: c.temporaryPassword),
      action: l.adminTempDone,
      showCancel: false,
      barrierDismissible: false,
      confirmKey: const Key('tempDone'),
      dialogKey: const Key('tempPasswordDialog'),
    );
  }

  Future<void> _create() async {
    final cred = await showFormSheet<AdminCredential>(context, builder: (_) => const _CreateSheet());
    if (cred == null || !mounted) return;
    _refresh();
    await _showTemporary(cred);
  }

  Future<void> _edit(AdminUser u) async {
    final ok = await showFormSheet<bool>(context, builder: (_) => _EditSheet(user: u));
    if (ok == true && mounted) {
      _refresh();
      _snack(AppLocalizations.of(context).adminSnackSaved);
    }
  }

  Future<void> _onAction(AdminUser u, _Act a) async {
    final l = AppLocalizations.of(context);
    final api = ref.read(apiClientProvider);
    final name = _nameOf(u);
    switch (a) {
      case _Act.edit:
        await _edit(u);
      case _Act.reset:
        final ok = await confirmAction(
          context,
          title: l.adminResetTitle(name),
          body: l.adminResetBody,
          action: l.adminResetAction,
          confirmKey: const Key('dialogConfirm'),
        );
        if (!ok || !mounted) return;
        try {
          final cred = await api.adminResetPassword(u.id);
          _refresh();
          if (mounted) await _showTemporary(cred);
        } catch (e) {
          _snack(_adminError(l, e));
        }
      case _Act.toggleDisabled:
        if (u.disabled) {
          await _run(() => api.adminPatchUser(u.id, disabled: false), l.adminSnackEnabled);
          return;
        }
        final ok = await confirmAction(
          context,
          title: l.adminDisableTitle(name),
          body: l.adminDisableBody,
          action: l.adminDisableAction,
          destructive: true,
          confirmKey: const Key('dialogConfirm'),
        );
        if (!ok || !mounted) return;
        await _run(() => api.adminPatchUser(u.id, disabled: true), l.adminSnackDisabled);
      case _Act.toggleAdmin:
        await _run(
          () => api.adminPatchUser(u.id, isAdmin: !u.isAdmin),
          u.isAdmin ? l.adminSnackAdminOff : l.adminSnackAdminOn,
        );
      case _Act.delete:
        final ok = await confirmAction(
          context,
          title: l.adminDeleteTitle(name),
          body: l.adminDeleteBody,
          action: l.adminMenuDelete,
          destructive: true,
          confirmKey: const Key('dialogConfirm'),
        );
        if (!ok || !mounted) return;
        await _run(() => api.adminDeleteUser(u.id), l.adminSnackDeleted);
    }
  }

  List<RowMenuItem<_Act>> _menu(AppLocalizations l, AdminUser u, String? myId) {
    final self = u.id == myId;
    return [
      RowMenuItem(value: _Act.edit, label: l.adminMenuEdit, key: const Key('menu-edit')),
      if (u.isPasswordAccount) RowMenuItem(value: _Act.reset, label: l.adminMenuReset, key: const Key('menu-reset')),
      // 자기 자신은 비활성화·관리자 해제·삭제를 못 한다(서버도 400).
      if (!self)
        RowMenuItem(
          value: _Act.toggleDisabled,
          label: u.disabled ? l.adminMenuEnable : l.adminMenuDisable,
          key: const Key('menu-disable'),
        ),
      if (!(self && u.isAdmin) && !(u.isAdmin && u.adminByEnv))
        RowMenuItem(
          value: _Act.toggleAdmin,
          label: u.isAdmin ? l.adminMenuRemoveAdmin : l.adminMenuMakeAdmin,
          key: const Key('menu-admin'),
        ),
      if (!self) RowMenuItem(value: _Act.delete, label: l.adminMenuDelete, destructive: true, key: const Key('menu-delete')),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.watch(authControllerProvider);
    final me = ref.read(authControllerProvider.notifier).me;
    final wide = MediaQuery.sizeOf(context).width >= adminWideBreakpoint;
    if (me != null && !me.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: Text(l.adminTitle)),
        body: Center(child: Text(l.adminForbidden, key: const Key('adminForbidden'))),
      );
    }
    final users = ref.watch(adminUsersProvider(_query));
    final searchField = TextField(
      key: const Key('adminSearch'),
      controller: _search,
      onChanged: _onSearch,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: l.adminSearch,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    );
    final newButton = FilledButton.icon(
      key: const Key('adminNew'),
      onPressed: _create,
      icon: const Icon(Icons.person_add_alt_1),
      label: Text(l.adminNew),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.adminTitle), actions: wide ? null : [IconButton(key: const Key('adminNewIcon'), tooltip: l.adminNew, icon: const Icon(Icons.person_add_alt_1), onPressed: _create)]),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: wide
                ? Row(children: [SizedBox(width: 360, child: searchField), const Spacer(), newButton])
                : searchField,
          ),
          Expanded(
            child: users.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l.adminLoadFailed, key: const Key('adminLoadFailed')),
                    TextButton(onPressed: _refresh, child: Text(l.commonRetry)),
                  ],
                ),
              ),
              data: (list) => list.isEmpty
                  ? Center(child: Text(l.adminEmpty, key: const Key('adminEmpty')))
                  : (wide ? _table(l, list, me?.id) : _list(l, list, me?.id)),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _badges(AppLocalizations l, AdminUser u) => [
    if (u.disabled) _Badge(l.adminBadgeDisabled, _BadgeKind.fail),
    if (u.isAdmin) _Badge(l.adminBadgeAdmin, _BadgeKind.accent),
    if (u.locked) _Badge(l.adminBadgeLocked, _BadgeKind.warn),
    if (u.mustChangePassword) _Badge(l.adminBadgeMustChange, _BadgeKind.warn),
  ];

  Widget _menuFor(AppLocalizations l, AdminUser u, String? myId) => RowMenu<_Act>(
    key: Key('adminMenu-${u.id}'),
    items: _menu(l, u, myId),
    onSelected: (a) => _onAction(u, a),
  );

  Widget _table(AppLocalizations l, List<AdminUser> list, String? myId) {
    final c = AppColors.of(context);
    const flex = [3, 2, 4, 3, 2];
    Widget cell(int i, Widget child) => Expanded(flex: flex[i], child: Padding(padding: const EdgeInsets.only(right: 12), child: child));
    final head = TextStyle(color: c.fg2, fontSize: 13, fontWeight: FontWeight.w600);
    return Column(
      key: const Key('adminTable'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 8),
          child: Row(
            children: [
              cell(0, Text(l.adminColId, style: head)),
              cell(1, Text(l.adminColName, style: head)),
              cell(2, Text(l.adminColStatus, style: head)),
              cell(3, Text(l.adminColLastLogin, style: head)),
              cell(4, Text(l.adminColCreated, style: head)),
              const SizedBox(width: 48),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final u = list[i];
              return Padding(
                key: ValueKey('adminRow-${u.id}'),
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(
                  children: [
                    cell(0, Text(u.id == myId ? '${u.loginName} (${l.adminSelf})' : u.loginName, overflow: TextOverflow.ellipsis)),
                    cell(1, Text(u.displayName ?? '', overflow: TextOverflow.ellipsis)),
                    cell(2, Wrap(spacing: 6, runSpacing: 4, children: _badges(l, u))),
                    cell(
                      3,
                      Text(
                        u.lastLoginAt == null ? l.adminNever : _fmt(u.lastLoginAt),
                        style: TextStyle(color: u.lastLoginAt == null ? c.fg2 : null),
                      ),
                    ),
                    cell(4, Text(_fmtDate(u.createdAt))),
                    _menuFor(l, u, myId),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _list(AppLocalizations l, List<AdminUser> list, String? myId) {
    final c = AppColors.of(context);
    return ListView.separated(
      key: const Key('adminList'),
      itemCount: list.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final u = list[i];
        final badges = _badges(l, u);
        return ListTile(
          key: ValueKey('adminRow-${u.id}'),
          title: Text(u.id == myId ? '${u.loginName} (${l.adminSelf})' : u.loginName),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((u.displayName ?? '').isNotEmpty) Text(u.displayName!),
              Text(
                '${l.adminColLastLogin} ${u.lastLoginAt == null ? l.adminNever : _fmt(u.lastLoginAt)}',
                style: TextStyle(color: c.fg2, fontSize: 12),
              ),
              if (badges.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Wrap(spacing: 6, runSpacing: 4, children: badges)),
            ],
          ),
          trailing: _menuFor(l, u, myId),
        );
      },
    );
  }
}

enum _BadgeKind { accent, fail, warn }

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.kind);
  final String text;
  final _BadgeKind kind;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final (bg, fg) = switch (kind) {
      _BadgeKind.accent => (c.accentSoft, c.accentStrong),
      _BadgeKind.fail => (c.failSoft, c.fail),
      _BadgeKind.warn => (c.warnSoft, c.warn),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// 임시 비밀번호를 한 번만 보여 주는 내용. 복사 버튼과 전달 안내.
class _TempPasswordBody extends StatelessWidget {
  const _TempPasswordBody({required this.user, required this.password});
  final AdminUser user;
  final String password;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.adminTempBody(_nameOf(user))),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.line)),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  password,
                  key: const Key('tempPassword'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: 1),
                ),
              ),
              TextButton.icon(
                key: const Key('tempCopy'),
                icon: const Icon(Icons.copy, size: 18),
                label: Text(l.adminTempCopy),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final msg = l.adminTempCopied;
                  await Clipboard.setData(ClipboardData(text: password));
                  messenger.showSnackBar(SnackBar(content: Text(msg)));
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CreateSheet extends ConsumerStatefulWidget {
  const _CreateSheet();

  @override
  ConsumerState<_CreateSheet> createState() => _CreateSheetState();
}

class _CreateSheetState extends ConsumerState<_CreateSheet> {
  final _username = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  String? _usernameErr, _passwordErr;

  @override
  void dispose() {
    _username.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FormSheet<AdminCredential>(
      title: l.adminCreateTitle,
      submitLabel: l.adminCreateSubmit,
      failureMessage: (e) => _adminError(l, e),
      children: [
        TextField(
          key: const Key('createUsername'),
          controller: _username,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
          decoration: InputDecoration(labelText: l.adminFieldUsername, errorText: _usernameErr, errorMaxLines: 2),
        ),
        TextField(key: const Key('createName'), controller: _name, decoration: InputDecoration(labelText: l.adminFieldName)),
        TextField(
          key: const Key('createPassword'),
          controller: _password,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: l.adminFieldPassword, errorText: _passwordErr, errorMaxLines: 2),
        ),
      ],
      onSubmit: () async {
        final badUser = !isValidUsername(_username.text);
        final badPw = _password.text.isNotEmpty && !isValidPassword(_password.text);
        setState(() {
          _usernameErr = badUser ? l.adminErrUsername : null;
          _passwordErr = badPw ? l.adminErrPassword : null;
        });
        if (badUser || badPw) return null;
        return ref.read(apiClientProvider).adminCreateUser(
          username: _username.text,
          displayName: _name.text,
          password: _password.text,
        );
      },
    );
  }
}

class _EditSheet extends ConsumerStatefulWidget {
  const _EditSheet({required this.user});
  final AdminUser user;

  @override
  ConsumerState<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends ConsumerState<_EditSheet> {
  late final _name = TextEditingController(text: widget.user.displayName ?? '');
  late final _username = TextEditingController(text: widget.user.username ?? '');
  String? _usernameErr, _nameErr;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final u = widget.user;
    return FormSheet<bool>(
      title: l.adminEditTitle,
      submitLabel: l.commonSave,
      failureMessage: (e) => _adminError(l, e),
      children: [
        if (u.isPasswordAccount)
          TextField(
            key: const Key('editUsername'),
            controller: _username,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
            decoration: InputDecoration(labelText: l.adminFieldUsername, errorText: _usernameErr, errorMaxLines: 2),
          ),
        TextField(
          key: const Key('editName'),
          controller: _name,
          maxLength: 40,
          decoration: InputDecoration(labelText: l.accountName, errorText: _nameErr),
        ),
      ],
      onSubmit: () async {
        final name = _name.text.trim();
        final uname = _username.text.trim();
        final badName = name.isEmpty || name.length > 40;
        final badUser = u.isPasswordAccount && !isValidUsername(uname);
        setState(() {
          _nameErr = badName ? l.accountNameErr : null;
          _usernameErr = badUser ? l.adminErrUsername : null;
        });
        if (badName || badUser) return null;
        // 바뀐 것만 보낸다.
        await ref.read(apiClientProvider).adminPatchUser(
          u.id,
          displayName: name == (u.displayName ?? '') ? null : name,
          username: (u.isPasswordAccount && uname != u.username) ? uname : null,
        );
        return true;
      },
    );
  }
}
