export interface RunnerCallerProfile {
  role: string;
  is_active: boolean;
}

export function isActiveOwner(
  profile: RunnerCallerProfile | null,
): boolean {
  return profile?.role === "owner" && profile.is_active === true;
}
