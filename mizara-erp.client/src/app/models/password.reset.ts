export class PasswordResetParms {
  username: string = '';
  email: string = '';
  code: string = '';
  password: string = '';
}

export class PasswordResetResult {
  id: number = 0;
  message: string = '';
  email: string = '';
  name: string = '';
}

