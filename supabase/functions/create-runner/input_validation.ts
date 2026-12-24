const emailPattern =
  /^[^\s@]+@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$/;

export function isValidRunnerEmail(email: string): boolean {
  return email.length <= 320 && emailPattern.test(email);
}

export function isValidRunnerPhone(phone: string): boolean {
  if (!/^\+?[0-9][0-9 ()-]*$/.test(phone)) return false;
  const digits = phone.replace(/\D/g, "");
  return digits.length >= 7 && digits.length <= 20 && phone.length <= 24;
}
