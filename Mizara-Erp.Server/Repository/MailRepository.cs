using MailKit.Net.Smtp;
using MailKit.Security;
using MimeKit;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Repository
{
    public class MailRepository : IMail
    {
        private readonly IConfiguration configuration;

        public MailRepository(IConfiguration configuration)
        {
            this.configuration = configuration;
        }

        public void sendMail(string to, string subject, string body)
        {
            var message = new MimeMessage();
            message.From.Add(new MailboxAddress(configuration["Smtp:FromName"] + "", configuration["Smtp:FromEmail"] + ""));
            message.To.Add(MailboxAddress.Parse(to));
            message.Subject = subject;
            message.Body = new TextPart("plain") { Text = body };
            message.Body = new TextPart("plain") { Text = body + "\n\nRegards,\nIT Support\nMizara" };

            int port = configuration.GetValue<int>("Smtp:Port");
            using var client = new SmtpClient();
            client.Connect(configuration["Smtp:Host"] + "", port, port == 465 ? SecureSocketOptions.SslOnConnect : SecureSocketOptions.StartTls);
            client.Authenticate(configuration["Smtp:UserName"] + "", configuration["Smtp:Password"] + "");
            client.Send(message);
            client.Disconnect(true);
        }
    }
}