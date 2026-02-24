// Voice recorder for LearnSpanish
// Uses MediaRecorder API to capture audio from the browser microphone
// Sends audio data back to Shiny server as base64-encoded WAV

let mediaRecorder = null;
let audioChunks = [];
let targetInputId = null;

// Handle start recording message from Shiny
Shiny.addCustomMessageHandler('startRecording', function(message) {
  targetInputId = message.inputId;
  audioChunks = [];

  navigator.mediaDevices.getUserMedia({
    audio: {
      channelCount: 1,
      sampleRate: 16000,
      echoCancellation: true,
      noiseSuppression: true
    }
  })
  .then(function(stream) {
    mediaRecorder = new MediaRecorder(stream, {
      mimeType: 'audio/webm;codecs=opus'
    });

    mediaRecorder.ondataavailable = function(event) {
      if (event.data.size > 0) {
        audioChunks.push(event.data);
      }
    };

    mediaRecorder.onstop = function() {
      const audioBlob = new Blob(audioChunks, { type: 'audio/webm' });

      // Convert to base64 and send to Shiny
      const reader = new FileReader();
      reader.onloadend = function() {
        const base64data = reader.result.split(',')[1];
        Shiny.setInputValue(targetInputId, base64data, {priority: 'event'});
      };
      reader.readAsDataURL(audioBlob);

      // Stop all tracks
      stream.getTracks().forEach(function(track) { track.stop(); });
    };

    mediaRecorder.start();
  })
  .catch(function(err) {
    console.error('Microphone access denied:', err);
    alert('Microphone access is required for voice practice. Please allow microphone access and try again.');
  });
});

// Handle stop recording message from Shiny
Shiny.addCustomMessageHandler('stopRecording', function(message) {
  if (mediaRecorder && mediaRecorder.state === 'recording') {
    mediaRecorder.stop();
  }
});
