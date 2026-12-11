using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text;
using Microsoft.IdentityModel.Tokens;
using Services;

namespace SamuraiSwordAPI;

public sealed class TokenService(IConfiguration configuration)
{
    public const string Issuer = "SamuraiSwordAPI";
    public const string Audience = "SamuraiSwordClient";

    public SymmetricSecurityKey Key
    {
        get
        {
            var secret = configuration["Jwt:Key"] ?? throw new InvalidOperationException("Jwt:Key is required.");
            if (Encoding.UTF8.GetByteCount(secret) < 32) throw new InvalidOperationException("Jwt:Key must contain at least 32 UTF-8 bytes.");
            return new SymmetricSecurityKey(Encoding.UTF8.GetBytes(secret));
        }
    }

    public object Issue(AuthSession session)
    {
        var expires = DateTimeOffset.UtcNow.AddHours(12);
        var token = new JwtSecurityToken(Issuer, Audience,
            [new Claim(JwtRegisteredClaimNames.Sub, session.User.Id.ToString())],
            expires: expires.UtcDateTime,
            signingCredentials: new SigningCredentials(Key, SecurityAlgorithms.HmacSha256));
        return new
        {
            accessToken = new JwtSecurityTokenHandler().WriteToken(token),
            expiresAt = expires,
            user = session.User,
            games = session.Games,
            gamesLoadFailed = session.GamesLoadFailed
        };
    }
}
