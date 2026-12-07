class User {
  final int id;
  final String name;
  final String username;
  final String email;
  final int roleId;
  final String roleName;
  final String isAdmin;
  final String activeYn;

  User({
    this.id = 0,
    this.name = '',
    this.username = '',
    this.email = '',
    this.roleId = 0,
    this.roleName = '',
    this.isAdmin = 'N',
    this.activeYn = 'Y',
  });

  factory User.fromJson(Map<String, dynamic>? json) {
    if (json == null) return User();

    int findInt(List<String> keys) {
      for (final k in keys) {
        if (json[k] != null) {
          if (json[k] is int) return json[k];
          final parsed = int.tryParse('${json[k]}');
          if (parsed != null) return parsed;
        }
      }
      return 0;
    }

    String findStr(List<String> keys) {
      for (final k in keys) {
        if (json[k] != null) return json[k].toString();
      }
      return '';
    }

    return User(
      id: findInt(['u_id', 'usr_id', 'id', 'userId']),
      name: findStr(['u_name', 'usr_name', 'name', 'fullName']),
      username: findStr(['u_username', 'usr_username', 'username', 'userName']),
      email: findStr(['u_email', 'usr_email', 'email']),
      roleId: findInt(['u_role_id', 'usr_role_id', 'roleId', 'role_id']),
      roleName: findStr(['u_role_name', 'usr_role_name', 'roleName', 'role']),
      isAdmin: findStr(['u_is_admin', 'usr_is_admin', 'isAdmin']),
      activeYn: findStr(['u_active_yn', 'usr_active_yn', 'activeYn']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'u_id': id,
      'u_name': name,
      'u_username': username,
      'u_email': email,
      'u_role_id': roleId,
      'u_role_name': roleName,
      'u_is_admin': isAdmin,
      'u_active_yn': activeYn,
    };
  }
}

class Credentials {
  final String username;
  final String token;
  final String message;
  final User? user;

  Credentials({
    this.username = '',
    this.token = '',
    this.message = '',
    this.user,
  });

  factory Credentials.fromJson(Map<String, dynamic> json) {
    return Credentials(
      username: json['username']?.toString() ?? '',
      token: json['token']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      user: json['user'] != null ? User.fromJson(json['user']) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'username': username,
      'token': token,
      'message': message,
      'user': user?.toJson(),
    };
  }
}
