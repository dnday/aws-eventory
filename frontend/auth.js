// Daftar dan masuk lewat Amazon Cognito (API publik Cognito, tanpa library tambahan).
const Auth = (() => {
  const { region, userPoolClientId } = window.APP_CONFIG;
  const KEY = "eventory-session";
  const MESSAGES = {
    NotAuthorizedException: "Email atau password salah.",
    UserNotFoundException: "Email atau password salah.",
    UsernameExistsException: "Email ini sudah terdaftar. Silakan masuk.",
    InvalidPasswordException: "Password minimal 8 karakter dan harus ada huruf kecil serta angka.",
    InvalidParameterException: "Email atau password tidak valid.",
    TooManyRequestsException: "Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.",
  };

  async function cognito(action, body) {
    const res = await fetch(`https://cognito-idp.${region}.amazonaws.com/`, {
      method: "POST",
      headers: { "content-type": "application/x-amz-json-1.1",
                 "x-amz-target": "AWSCognitoIdentityProviderService." + action },
      body: JSON.stringify({ ClientId: userPoolClientId, ...body }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const type = (data.__type || "").split("#").pop();
      throw new Error(MESSAGES[type] || data.message || "Terjadi kesalahan.");
    }
    return data;
  }

  // Isi ID token (sudah diverifikasi API Gateway di setiap request; di sini hanya dibaca untuk tampilan)
  function claims(jwt) {
    const part = jwt.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    return JSON.parse(decodeURIComponent(escape(atob(part))));
  }

  function save(session) {
    try { sessionStorage.setItem(KEY, JSON.stringify(session)); } catch (e) { /* storage tidak tersedia */ }
    current = session;
  }

  let current = null;
  try { current = JSON.parse(sessionStorage.getItem(KEY)); } catch (e) { current = null; }

  return {
    signUp: (email, password) =>
      cognito("SignUp", { Username: email, Password: password, UserAttributes: [{ Name: "email", Value: email }] }),
    async signIn(email, password) {
      const { AuthenticationResult: r } = await cognito("InitiateAuth", {
        AuthFlow: "USER_PASSWORD_AUTH", AuthParameters: { USERNAME: email, PASSWORD: password } });
      const c = claims(r.IdToken);
      save({ token: r.IdToken, sub: c.sub, email: c.email, exp: c.exp,
             isOrganizer: (c["cognito:groups"] || []).includes("penyelenggara") });
    },
    signOut() {
      try { sessionStorage.removeItem(KEY); } catch (e) { /* abaikan */ }
      current = null;
    },
    // null jika belum login atau token sudah kedaluwarsa
    user() {
      if (current && current.token && current.exp * 1000 > Date.now() + 30000) return current;
      return null;
    },
  };
})();
