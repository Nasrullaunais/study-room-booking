import ballerina/email;
import ballerina/log;

configurable string smtpHost = "127.0.0.1";
configurable int smtpPort = 1025;
configurable string emailDomain = "university.lk";
configurable string emailFrom = "bookings@university.lk";
configurable boolean emailEnabled = true;

isolated function makeSmtpClient() returns email:SmtpClient|error {
    return new (smtpHost, "", "", {port: smtpPort, security: email:START_TLS_NEVER});
}

isolated function sendBookingConfirmation(Booking & readonly booking, string roomName) {
    string subject = string `Booking confirmed: ${roomName}`;
    string body = string `Hi ${booking.username},

Your booking #${booking.id} is confirmed.
Room: ${roomName} (Room #${booking.roomId})
Start: ${booking.startTime}
End: ${booking.endTime}

Please check in within 15 minutes of your start time.`;
    sendBookingEmail(booking, subject, body);
}

isolated function sendBookingCancellation(Booking & readonly booking, string roomName) {
    string subject = string `Booking cancelled: ${roomName}`;
    string body = string `Hi ${booking.username},

Your booking #${booking.id} has been cancelled.
Room: ${roomName} (Room #${booking.roomId})
Start: ${booking.startTime}
End: ${booking.endTime}`;
    sendBookingEmail(booking, subject, body);
}

isolated function sendBookingEmail(Booking & readonly booking, string subject, string body) {
    if !emailEnabled {
        return;
    }
    email:SmtpClient|error smtpClient = makeSmtpClient();
    if smtpClient is error {
        log:printWarn("Could not connect to mail server", 'error = smtpClient, bookingId = booking.id);
        return;
    }
    email:Message message = {
        to: string `${booking.username}@${emailDomain}`,
        'from: emailFrom,
        subject,
        body
    };
    email:Error? sendResult = smtpClient->sendMessage(message);
    if sendResult is email:Error {
        log:printWarn("Could not send booking email", 'error = sendResult, bookingId = booking.id);
    }
}
