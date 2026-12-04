import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool isRegister = false;
  bool isLoading = false;

  Future<void> _submit() async {
    String rawUsername = _usernameController.text.trim().toLowerCase().replaceAll('@', '').replaceAll(' ', '');
    String password = _passwordController.text.trim();

    if (rawUsername.isEmpty || password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('সঠিক Username এবং কমপক্ষে ৬ সংখ্যার Password দিন')),
      );
      return;
    }

    setState(() => isLoading = true);
    String fakeEmail = '$rawUsername@tokchat.app';

    try {
      if (isRegister) {
        final existing = await FirebaseFirestore.instance
            .collection('users')
            .where('username', isEqualTo: '@$rawUsername')
            .get();

        if (existing.docs.isNotEmpty) {
          throw Exception('এই Username (@$rawUsername) আগেই নেওয়া হয়েছে! অন্য নাম দিন।');
        }

        UserCredential cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: fakeEmail,
          password: password,
        );

        String displayName = _nameController.text.trim().isEmpty ? rawUsername : _nameController.text.trim();
        await cred.user?.updateDisplayName(displayName);

        await FirebaseFirestore.instance.collection('users').doc(cred.user!.uid).set({
          'uid': cred.user!.uid,
          'name': displayName,
          'username': '@$rawUsername',
          'bio': 'Hey there! I am using TokChat.',
          'photoUrl': '',
          'coverUrl': '',
          'note': 'Whisper, whisper',
          'isActive': true,
          'activeVisibility': 'Public',
          'isPrivate': false,
          'directMessages': 'Everyone',
          'displayProfileOnShare': true,
          'allowDownloads': true,
          'followingListVisibility': 'Everyone',
          'profileViewers': true,
          'language': 'English',
          'followers': [],
          'following': [],
          'blockedUsers': [],
          'starredChats': [],
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: fakeEmail,
          password: password,
        );
      }
    } on FirebaseAuthException catch (e) {
      String msg = 'লগইন সমস্যা হয়েছে: ${e.message}';
      if (e.code == 'invalid-credential' || e.code == 'user-not-found' || e.code == 'wrong-password') {
        msg = 'Username বা Password ভুল! নতুন হলে নিচে "Create Account" করুন।';
      } else if (e.code == 'email-already-in-use') {
        msg = 'এই Username দিয়ে আগেই অ্যাকাউন্ট খোলা আছে! Log In করুন।';
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceAll('Exception: ', '')), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            children: [
              const Icon(Icons.chat_bubble_rounded, size: 75, color: Color(0xFFFE2C55)),
              const SizedBox(height: 12),
              const Text('TokChat', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.black)),
              const SizedBox(height: 30),
              if (isRegister)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: 'Full Name (যেমন: Sabbir Ahmed)',
                      prefixIcon: const Icon(Icons.person_outline),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              TextField(
                controller: _usernameController,
                decoration: InputDecoration(
                  labelText: 'Username (যেমন: sabbir07)',
                  prefixIcon: const Icon(Icons.alternate_email),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _passwordController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Password (কমপক্ষে ৬ সংখ্যা)',
                  prefixIcon: const Icon(Icons.lock_outline),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFE2C55),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: isLoading ? null : _submit,
                  child: isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : Text(isRegister ? 'Create Account' : 'Log In', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => setState(() => isRegister = !isRegister),
                child: Text(
                  isRegister ? 'আগেই অ্যাকাউন্ট আছে? Log In করুন' : 'নতুন ইউজার? Create Account করুন',
                  style: const TextStyle(color: Color(0xFFFE2C55), fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
