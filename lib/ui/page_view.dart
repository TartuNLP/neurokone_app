import 'package:flutter/material.dart';

//Template for a page widget. Colours come from the theme (lib/ui/theme.dart).
class NewPage {
  static Scaffold createScaffoldView(
      {required Widget appBarTitle,
      required Widget body,
      Widget? scrollButton,
      Widget? bottom}) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false, //disables back button
        toolbarHeight: 56,
        titleSpacing: 12,
        title: appBarTitle,
      ),
      body: SafeArea(child: body),
      floatingActionButton: scrollButton,
      bottomSheet: bottom,
    );
  }
}
