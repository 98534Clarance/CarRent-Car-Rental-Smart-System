export interface AdminCreateUserError {
  code?: string;
  status?: number;
}

export interface PublicCreateUserFailure {
  status: number;
  message: string;
}

export function mapCreateUserFailure(
  error: AdminCreateUserError | null,
): PublicCreateUserFailure {
  if (
    error?.status === 409 ||
    error?.code === "user_already_exists" ||
    error?.code === "email_exists"
  ) {
    return {
      status: 409,
      message: "An account with this email already exists.",
    };
  }

  if (error?.status === 400 || error?.status === 422) {
    return {
      status: 400,
      message: "The email or password does not meet account requirements.",
    };
  }

  if (error?.status === 429) {
    return {
      status: 429,
      message: "Too many account creation attempts. Please try again later.",
    };
  }

  return {
    status: 502,
    message: "Unable to create the account right now. Please try again later.",
  };
}
