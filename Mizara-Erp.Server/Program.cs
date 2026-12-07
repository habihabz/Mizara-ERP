using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Repository;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi.Models;
using QuestPDF.Infrastructure;
using System.Text;

var builder = WebApplication.CreateBuilder(args);

var jwtKey = builder.Configuration["Jwt:Key"]
    ?? throw new InvalidOperationException("Jwt:Key is missing from configuration.");

// Register services
builder.Services.AddSingleton<IJwtAuthManager, JwtAuthManager>();

builder.Services.AddAuthentication(options =>
{
    options.DefaultAuthenticateScheme = JwtBearerDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = JwtBearerDefaults.AuthenticationScheme;
})
.AddJwtBearer(options =>
{
    options.RequireHttpsMetadata = false;
    options.SaveToken = true;
    options.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuerSigningKey = true,
        IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtKey)),
        ValidateIssuer = false,
        ValidateAudience = false,
        ValidateLifetime = true,
        ClockSkew = TimeSpan.Zero
    };
});

var allowedWebOrigins = builder.Configuration.GetSection("AllowedWebOrigins").Get<string[]>() 
    ?? new[]
    {
        "https://localhost:4200",
        "http://localhost:4200",
        "http://localhost:1027"
    };

var mobileApiKey = builder.Configuration["MobileApp:ApiKey"]
    ?? throw new InvalidOperationException("MobileApp:ApiKey is missing from configuration.");

builder.Services.AddCors(options =>
{
    options.AddPolicy("CorsPolicy", policyBuilder =>
    {
        policyBuilder
            .SetIsOriginAllowed(origin =>
            {
                if (string.IsNullOrEmpty(origin)) return false;
                var trimmed = origin.TrimEnd('/');
                return allowedWebOrigins.Any(o => o.TrimEnd('/').Equals(trimmed, StringComparison.OrdinalIgnoreCase))
                    || origin.StartsWith("http://localhost:")
                    || origin.StartsWith("https://localhost:")
                    || origin.StartsWith("http://127.0.0.1:")
                    || origin.StartsWith("https://127.0.0.1:");
            })
            .AllowAnyMethod()
            .AllowAnyHeader()
            .AllowCredentials();
    });
});


// Add services to the container
builder.Services.AddControllers();
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(options =>
{
    options.SwaggerDoc("v1", new OpenApiInfo { Title = "My API", Version = "v1" });
    options.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme
    {
        Name = "Authorization",
        Type = SecuritySchemeType.Http,
        Scheme = "Bearer",
        BearerFormat = "JWT",
        In = ParameterLocation.Header,
        Description = "JWT Authorization header using the Bearer scheme. Example: \"Bearer {token}\""
    });
    options.AddSecurityRequirement(new OpenApiSecurityRequirement
    {
        {
            new OpenApiSecurityScheme
            {
                Reference = new OpenApiReference
                {
                    Type = ReferenceType.SecurityScheme,
                    Id = "Bearer"
                }
            },
            new string[] {}
        }
    });
});
builder.Services.AddDbContext<DBContext>(options =>
{
    var connectionString = builder.Environment.IsDevelopment()
        ? builder.Configuration.GetConnectionString("DevelopmentConnectionStr")
        : builder.Configuration.GetConnectionString("ConnectionStr");

    if (string.IsNullOrWhiteSpace(connectionString))
        throw new InvalidOperationException("Database connection string is missing.");

    options.UseSqlServer(
        connectionString,
        sqlServerOptions => sqlServerOptions.EnableRetryOnFailure(
            maxRetryCount: 5,
            maxRetryDelay: TimeSpan.FromSeconds(60),
            errorNumbersToAdd: null
        )
    )
    // 🔍 SHOW GENERATED SQL
    .EnableSensitiveDataLogging()
    .LogTo(Console.WriteLine, LogLevel.Information);
});

// Register repositories
builder.Services.AddTransient<IUser, UserRepository>();
builder.Services.AddTransient<IRole, RoleRepository>();
builder.Services.AddTransient<ILogin, LoginRepository>();
builder.Services.AddTransient<IMenu, MenuRepository>();
builder.Services.AddTransient<IRoleMenu, RoleMenuRepository>();
builder.Services.AddTransient<IMake, MakeRepository>();
builder.Services.AddTransient<IMasterData, MasterDataRepository>();
builder.Services.AddTransient<ISupplier, SupplierRepository>();
builder.Services.AddTransient<ICustomer, CustomerRepository>();
builder.Services.AddTransient<IShop, ShopRepository>();
builder.Services.AddTransient<ICountryCode, CountryCodeRepository>();
builder.Services.AddTransient<IErrorLog, ErrorLogRepository>();
builder.Services.AddTransient<IReport, ReportRepository>();
builder.Services.AddTransient<IAIService, AIRepository>();
builder.Services.AddTransient<ITableDetail, TableDetailRepository>();
builder.Services.AddTransient<IAiRule, AiRuleRepository>();
builder.Services.AddTransient<IChat, ChatRepository>();
builder.Services.AddTransient<IMail, MailRepository>();
builder.Services.AddTransient<IAppConstant, AppConstantRepository>();


builder.Services.AddHttpClient();
builder.Logging.AddFilter("System.Net.Http.HttpClient", LogLevel.None);
builder.Logging.AddFilter("Microsoft", LogLevel.Warning);
builder.Logging.AddFilter("Microsoft.AspNetCore.Watch", LogLevel.None);

QuestPDF.Settings.License = LicenseType.Community;

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles();

app.UseCors("CorsPolicy");

app.Use(async (context, next) =>
{
    var path = context.Request.Path.Value ?? "";

    // Allow Swagger, root, static files, and CORS preflight OPTIONS requests without key/origin checks
    if (context.Request.Method.Equals("OPTIONS", StringComparison.OrdinalIgnoreCase) ||
        path.StartsWith("/swagger", StringComparison.OrdinalIgnoreCase) ||
        path.StartsWith("/Index.html", StringComparison.OrdinalIgnoreCase) ||
        path == "/" ||
        !path.StartsWith("/api/", StringComparison.OrdinalIgnoreCase))
    {
        await next();
        return;
    }

    // 1. Check if request origin matches allowed websites or local dev ports
    var origin = context.Request.Headers["Origin"].ToString().TrimEnd('/');
    bool isAllowedWebOrigin = !string.IsNullOrEmpty(origin) &&
        (allowedWebOrigins.Any(o => o.TrimEnd('/').Equals(origin, StringComparison.OrdinalIgnoreCase)) ||
         origin.StartsWith("http://localhost:") ||
         origin.StartsWith("https://localhost:") ||
         origin.StartsWith("http://127.0.0.1:") ||
         origin.StartsWith("https://127.0.0.1:"));

    // 2. Check if request provides the mobile application unique key
    var clientMobileKey = context.Request.Headers["X-Mobile-Key"].ToString();
    bool isValidMobileKey = !string.IsNullOrEmpty(clientMobileKey) && clientMobileKey == mobileApiKey;

    if (isAllowedWebOrigin || isValidMobileKey)
    {
        await next();
    }
    else
    {
        context.Response.StatusCode = StatusCodes.Status403Forbidden;
        context.Response.ContentType = "application/json";
        await context.Response.WriteAsync("{\"error\":\"Forbidden: Request must come from an authorized website or provide a valid mobile application key.\"}");
    }
});
app.UseSwagger();
app.UseSwaggerUI(c =>
{
    c.SwaggerEndpoint("/swagger/v1/swagger.json", "My API V1");
    c.RoutePrefix = "swagger";
});
app.UseDeveloperExceptionPage();
app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers();
app.MapFallbackToFile("/Index.html");

app.Run();
